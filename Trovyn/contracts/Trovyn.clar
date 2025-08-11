;; Trovyn: Bitcoin-Backed Precious Metal Synthetic Assets
;; Core contract that allows users to forge precious metal synthetic assets backed by Bitcoin

(define-constant vault-master tx-sender)
(define-constant err-master-only (err u200))
(define-constant err-insufficient-reserves (err u201))
(define-constant err-minimum-forge (err u202))
(define-constant err-maximum-forge (err u203))
(define-constant err-invalid-metal (err u204))
(define-constant err-unsafe-backing (err u205))
(define-constant err-vault-not-found (err u206))
(define-constant err-unauthorized-access (err u207))
(define-constant err-stale-valuation (err u208))
(define-constant err-transfer-blocked (err u209))
(define-constant err-vault-still-active (err u210))
(define-constant err-invalid-commission (err u211))
(define-constant err-council-only (err u212))
(define-constant err-appraiser-only (err u213))
(define-constant err-vault-locked (err u214))
(define-constant err-waiting-period (err u215))

;; Define minimum backing ratio (175%)
(define-constant min-backing-ratio u175)

;; Define minimum and maximum forge amounts
(define-constant min-forge-amount u50000000) ;; 0.5 STX
(define-constant max-forge-amount u20000000000000) ;; 200,000 STX

;; Valuation expiration time in blocks
(define-constant valuation-expiration-blocks u120) ;; ~20 hours

;; Protocol commission settings (basis points - 100 = 1%)
(define-data-var forging-commission uint u75) ;; 0.75% commission on forging
(define-data-var melting-commission uint u40) ;; 0.4% commission on melting
(define-data-var liquidation-fee uint u600) ;; 6% fee on liquidation

;; Protocol earnings tracking
(define-data-var total-vault-earnings uint u0)

;; Contract lock control
(define-data-var vault-locked bool false)

;; Council control
(define-map authorized-council 
  { councilor: principal }
  { can-manage-params: bool }
)

;; Appraiser control
(define-map authorized-appraisers
  { appraiser: principal }
  { can-update-valuations: bool }
)

;; Waiting periods for operations (in blocks)
(define-data-var melting-waiting-period uint u15) ;; ~150 minutes

;; Define supported precious metals
(define-map supported-metals
  { metal-id: (string-ascii 10) }
  { 
    is-tradeable: bool,
    precision: uint
  }
)

;; Define valuation feed directly in this contract
(define-map metal-valuations
  { metal-id: (string-ascii 10) }
  {
    valuation: uint,
    last-appraised: uint,
    appraiser: principal
  }
)

;; Track user vaults
(define-map user-vaults
  { holder: principal, metal-id: (string-ascii 10) }
  {
    reserve-amount: uint,
    metal-tokens: uint,
    vault-opened: uint,
    last-modified: uint
  }
)

;; Keep track of total amounts
(define-map metal-reserves
  { metal-id: (string-ascii 10) }
  {
    total-reserves: uint,
    total-tokens: uint
  }
)

;; Contract council functions

;; Add a councilor
(define-public (appoint-councilor (councilor principal))
  (begin
    (asserts! (is-eq tx-sender vault-master) err-master-only)
    (map-set authorized-council
      { councilor: councilor }
      { can-manage-params: true }
    )
    (ok true)
  )
)

;; Remove a councilor
(define-public (dismiss-councilor (councilor principal))
  (begin
    (asserts! (is-eq tx-sender vault-master) err-master-only)
    (map-delete authorized-council { councilor: councilor })
    (ok true)
  )
)

;; Add an appraiser
(define-public (certify-appraiser (appraiser principal))
  (begin
    (asserts! (is-eq tx-sender vault-master) err-master-only)
    (map-set authorized-appraisers
      { appraiser: appraiser }
      { can-update-valuations: true }
    )
    (ok true)
  )
)

;; Remove an appraiser
(define-public (revoke-appraiser (appraiser principal))
  (begin
    (asserts! (is-eq tx-sender vault-master) err-master-only)
    (map-delete authorized-appraisers { appraiser: appraiser })
    (ok true)
  )
)

;; Emergency lock vault
(define-public (set-vault-lock-state (locked bool))
  (begin
    (asserts! (is-authorized-councilor) err-council-only)
    (var-set vault-locked locked)
    (ok locked)
  )
)

;; Update protocol commissions
(define-public (update-vault-commissions (new-forging-commission uint) (new-melting-commission uint) (new-liquidation-fee uint))
  (begin
    (asserts! (is-authorized-councilor) err-council-only)
    ;; Validate commission ranges (max 7% for regular fees, max 12% for liquidation)
    (asserts! (and (<= new-forging-commission u700) (<= new-melting-commission u700)) err-invalid-commission)
    (asserts! (<= new-liquidation-fee u1200) err-invalid-commission)
    
    (var-set forging-commission new-forging-commission)
    (var-set melting-commission new-melting-commission)
    (var-set liquidation-fee new-liquidation-fee)
    (ok true)
  )
)

;; Update waiting periods
(define-public (adjust-waiting-period (new-melting-waiting-period uint))
  (begin
    (asserts! (is-authorized-councilor) err-council-only)
    (var-set melting-waiting-period new-melting-waiting-period)
    (ok true)
  )
)

;; Withdraw vault earnings
(define-public (claim-vault-earnings (beneficiary principal))
  (let
    (
      (earnings-amount (var-get total-vault-earnings))
    )
    (asserts! (is-eq tx-sender vault-master) err-master-only)
    (asserts! (> earnings-amount u0) err-insufficient-reserves)
    
    ;; Reset earnings
    (var-set total-vault-earnings u0)
    
    ;; Transfer earnings to beneficiary
    (try! (as-contract (stx-transfer? earnings-amount (as-contract tx-sender) beneficiary)))
    
    (ok earnings-amount)
  )
)

;; Initialize supported precious metals
(define-public (register-metal (metal-id (string-ascii 10)) (precision uint))
  (begin
    (asserts! (is-eq tx-sender vault-master) err-master-only)
    (map-set supported-metals
      { metal-id: metal-id }
      {
        is-tradeable: true,
        precision: precision
      }
    )
    (map-set metal-reserves
      { metal-id: metal-id }
      {
        total-reserves: u0,
        total-tokens: u0
      }
    )
    (ok true)
  )
)

;; Update valuation feed (can be done by vault master or authorized appraisers)
(define-public (appraise-metal (metal-id (string-ascii 10)) (valuation uint))
  (let
    (
      (metal (unwrap! (get-metal-info metal-id) err-invalid-metal))
      (current-valuation-data (default-to 
                            { valuation: u0, last-appraised: u0, appraiser: vault-master }
                            (map-get? metal-valuations { metal-id: metal-id })))
    )
    ;; Check if appraiser is authorized
    (asserts! (is-authorized-appraiser) err-appraiser-only)
    (asserts! (is-eq (get is-tradeable metal) true) err-invalid-metal)
    
    ;; Set the new valuation
    (map-set metal-valuations
      { metal-id: metal-id }
      {
        valuation: valuation,
        last-appraised: stacks-block-height,
        appraiser: tx-sender
      }
    )
    
    (ok valuation)
  )
)

;; Get valuation from the internal feed
(define-read-only (get-metal-valuation (metal-id (string-ascii 10)))
  (let
    (
      (valuation-data (unwrap! (map-get? metal-valuations { metal-id: metal-id }) err-invalid-metal))
      (last-appraised (get last-appraised valuation-data))
      (valuation-age (- stacks-block-height last-appraised))
    )
    ;; Check if valuation is fresh enough
    (asserts! (< valuation-age valuation-expiration-blocks) err-stale-valuation)
    
    (ok {
      valuation: (get valuation valuation-data),
      last-appraised: last-appraised
    })
  )
)

;; Helper to calculate commission
(define-read-only (calculate-commission (amount uint) (commission-rate uint))
  (/ (* amount commission-rate) u10000)
)

;; Forge new synthetic precious metal position
(define-public (forge-metal-tokens 
    (metal-id (string-ascii 10)) 
    (reserve-amount uint) 
    (token-amount uint))
  (let
    (
      (metal (unwrap! (get-metal-info metal-id) err-invalid-metal))
      (valuation-result (unwrap! (get-metal-valuation metal-id) err-invalid-metal))
      (metal-valuation (get valuation valuation-result))
      (commission-amount (calculate-commission reserve-amount (var-get forging-commission)))
      (effective-reserve (- reserve-amount commission-amount))
      (reserve-value (* effective-reserve u100000000))
      (token-value (* token-amount metal-valuation))
      (backing-ratio (/ (* reserve-value u100) token-value))
      (holder-key { holder: tx-sender, metal-id: metal-id })
      (metal-key { metal-id: metal-id })
      (existing-reserves (default-to { total-reserves: u0, total-tokens: u0 } 
                      (map-get? metal-reserves metal-key)))
      (existing-vault (map-get? user-vaults holder-key))
    )
    ;; Check if vault is locked
    (asserts! (not (var-get vault-locked)) err-vault-locked)
    
    ;; Check if token position would be valid
    (asserts! (>= token-amount min-forge-amount) err-minimum-forge)
    (asserts! (<= token-amount max-forge-amount) err-maximum-forge)
    (asserts! (>= backing-ratio min-backing-ratio) err-insufficient-reserves)
    (asserts! (is-eq (get is-tradeable metal) true) err-invalid-metal)
    
    ;; Transfer reserve from user to contract
    (try! (stx-transfer? reserve-amount tx-sender (as-contract tx-sender)))
    
    ;; Update vault earnings
    (var-set total-vault-earnings (+ (var-get total-vault-earnings) commission-amount))
    
    ;; Create or update vault
    (match existing-vault
      existing-pos ;; Update existing vault
      (map-set user-vaults
        holder-key
        {
          reserve-amount: (+ (get reserve-amount existing-pos) effective-reserve),
          metal-tokens: (+ (get metal-tokens existing-pos) token-amount),
          vault-opened: (get vault-opened existing-pos),
          last-modified: stacks-block-height
        }
      )
      ;; Create new vault
      (map-set user-vaults
        holder-key
        {
          reserve-amount: effective-reserve,
          metal-tokens: token-amount,
          vault-opened: stacks-block-height,
          last-modified: stacks-block-height
        }
      )
    )
    
    ;; Update metal reserves
    (map-set metal-reserves
      metal-key
      {
        total-reserves: (+ (get total-reserves existing-reserves) effective-reserve),
        total-tokens: (+ (get total-tokens existing-reserves) token-amount)
      }
    )
    
    ;; Return success
    (ok token-amount)
  )
)

;; Add reserve to an existing vault
(define-public (reinforce-vault (metal-id (string-ascii 10)) (amount uint))
  (let
    (
      (holder-key { holder: tx-sender, metal-id: metal-id })
      (vault (unwrap! (map-get? user-vaults holder-key) err-vault-not-found))
      (metal-key { metal-id: metal-id })
      (existing-reserves (default-to { total-reserves: u0, total-tokens: u0 }
                      (map-get? metal-reserves metal-key)))
      (new-reserve-amount (+ (get reserve-amount vault) amount))
    )
    ;; Check if vault is locked
    (asserts! (not (var-get vault-locked)) err-vault-locked)
    
    ;; Transfer additional reserve
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update vault
    (map-set user-vaults
      holder-key
      {
        reserve-amount: new-reserve-amount,
        metal-tokens: (get metal-tokens vault),
        vault-opened: (get vault-opened vault),
        last-modified: stacks-block-height
      }
    )
    
    ;; Update metal reserves
    (map-set metal-reserves
      metal-key
      {
        total-reserves: (+ (get total-reserves existing-reserves) amount),
        total-tokens: (get total-tokens existing-reserves)
      }
    )
    
    (ok new-reserve-amount)
  )
)

;; Melt synthetic metal tokens and reclaim reserves
(define-public (melt-metal-tokens (metal-id (string-ascii 10)) (token-amount uint))
  (let
    (
      (holder-key { holder: tx-sender, metal-id: metal-id })
      (vault (unwrap! (map-get? user-vaults holder-key) err-vault-not-found))
      (metal-key { metal-id: metal-id })
      (existing-reserves (default-to { total-reserves: u0, total-tokens: u0 }
                       (map-get? metal-reserves metal-key)))
      (vault-tokens (get metal-tokens vault))
      (vault-reserves (get reserve-amount vault))
      (last-modified (get last-modified vault))
      (blocks-since-modification (- stacks-block-height last-modified))
    )
    ;; Check if vault is locked
    (asserts! (not (var-get vault-locked)) err-vault-locked)
    
    ;; Check melting waiting period
    (asserts! (>= blocks-since-modification (var-get melting-waiting-period)) err-waiting-period)
    
    ;; Check if user has enough tokens
    (asserts! (<= token-amount vault-tokens) err-insufficient-reserves)
    
    ;; Calculate reserves to return based on the proportion of tokens being melted
    (let
      (
        (melting-ratio (/ (* token-amount u100000000) vault-tokens))
        (reserves-to-return (/ (* vault-reserves melting-ratio) u100000000))
        (commission-amount (calculate-commission reserves-to-return (var-get melting-commission)))
        (net-reserves-return (- reserves-to-return commission-amount))
        (remaining-tokens (- vault-tokens token-amount))
        (remaining-reserves (- vault-reserves reserves-to-return))
      )
      ;; Update vault earnings
      (var-set total-vault-earnings (+ (var-get total-vault-earnings) commission-amount))
      
      ;; If melting all, delete the vault
      (if (is-eq remaining-tokens u0)
        (begin
          (map-delete user-vaults holder-key)
          
          ;; Update metal reserves
          (map-set metal-reserves
            metal-key
            {
              total-reserves: (- (get total-reserves existing-reserves) vault-reserves),
              total-tokens: (- (get total-tokens existing-reserves) vault-tokens)
            }
          )
        )
        (begin
          ;; Update vault with remaining amounts
          (map-set user-vaults
            holder-key
            {
              reserve-amount: remaining-reserves,
              metal-tokens: remaining-tokens,
              vault-opened: (get vault-opened vault),
              last-modified: stacks-block-height
            }
          )
          
          ;; Update metal reserves
          (map-set metal-reserves
            metal-key
            {
              total-reserves: (- (get total-reserves existing-reserves) reserves-to-return),
              total-tokens: (- (get total-tokens existing-reserves) token-amount)
            }
          )
        )
      )
      
      ;; Transfer reserves back to user
      (try! (as-contract (stx-transfer? net-reserves-return (as-contract tx-sender) tx-sender)))
      
      (ok {
        tokens-melted: token-amount,
        reserves-returned: net-reserves-return,
        commission-paid: commission-amount
      })
    )
  )
)

;; Get backing ratio helper function
(define-read-only (calculate-backing-ratio (reserve-amount uint) (token-amount uint) (metal-valuation uint))
  (let
    (
      (reserve-value (* reserve-amount u100000000))
      (token-value (* token-amount metal-valuation))
    )
    (/ (* reserve-value u100) token-value)
  )
)

;; Helper functions for internal authorization checks
(define-read-only (is-authorized-councilor)
  (or 
    (is-eq tx-sender vault-master)
    (is-some (map-get? authorized-council { councilor: tx-sender }))
  )
)

(define-read-only (is-authorized-appraiser)
  (or 
    (is-eq tx-sender vault-master)
    (is-some (map-get? authorized-appraisers { appraiser: tx-sender }))
  )
)

;; Read-only functions for UI
(define-read-only (get-vault (holder principal) (metal-id (string-ascii 10)))
  (map-get? user-vaults { holder: holder, metal-id: metal-id })
)

;; Get vault info for a holder
(define-read-only (get-vault-info (holder principal) (metal-id (string-ascii 10)))
  (let
    (
      (vault (unwrap! (map-get? user-vaults { holder: holder, metal-id: metal-id }) err-vault-not-found))
    )
    (ok {
      reserve-amount: (get reserve-amount vault),
      metal-tokens: (get metal-tokens vault),
      vault-opened: (get vault-opened vault),
      last-modified: (get last-modified vault)
    })
  )
)

;; Public function that can be called to check the backing ratio
(define-public (check-backing-ratio (holder principal) (metal-id (string-ascii 10)))
  (let
    (
      (vault (unwrap! (map-get? user-vaults { holder: holder, metal-id: metal-id }) err-vault-not-found))
      (valuation-result (unwrap! (get-metal-valuation metal-id) err-invalid-metal))
      (metal-valuation (get valuation valuation-result))
    )
    (ok (calculate-backing-ratio 
          (get reserve-amount vault) 
          (get metal-tokens vault) 
          metal-valuation))
  )
)

(define-read-only (get-metal-info (metal-id (string-ascii 10)))
  (map-get? supported-metals { metal-id: metal-id })
)

(define-read-only (get-metal-stats (metal-id (string-ascii 10)))
  (map-get? metal-reserves { metal-id: metal-id })
)

(define-read-only (get-current-valuation (metal-id (string-ascii 10)))
  (map-get? metal-valuations { metal-id: metal-id })
)

;; Protocol info functions
(define-read-only (get-vault-earnings)
  (var-get total-vault-earnings)
)

(define-read-only (get-commission-rates)
  {
    forging-commission: (var-get forging-commission),
    melting-commission: (var-get melting-commission),
    liquidation-fee: (var-get liquidation-fee)
  }
)

(define-read-only (get-vault-settings)
  {
    locked: (var-get vault-locked),
    min-backing-ratio: min-backing-ratio,
    melting-waiting-period: (var-get melting-waiting-period),
    valuation-expiration: valuation-expiration-blocks
  }
)