;; title: OrdinalSwap
;; version: 1.0.0
;; summary: Cross-chain AMM pool for bridging and swapping tokenized Bitcoin Ordinals against Stacks NFT derivatives
;; description: A decentralized exchange protocol enabling liquidity provision and atomic swaps between
;;              bridged Ordinals tokens and Stacks-native NFT derivatives with automated market making.

;; traits
(define-trait sip009-nft-trait
  (
    (get-last-token-id () (response uint uint))
    (get-token-uri (uint) (response (optional (string-ascii 256)) uint))
    (get-owner (uint) (response (optional principal) uint))
    (transfer (uint principal principal) (response bool uint))
  )
)

(define-trait sip010-ft-trait
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-name () (response (string-ascii 32) uint))
    (get-symbol () (response (string-ascii 32) uint))
    (get-decimals () (response uint uint))
    (get-balance (principal) (response uint uint))
    (get-total-supply () (response uint uint))
  )
)

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u1001))
(define-constant ERR-POOL-NOT-FOUND (err u1002))
(define-constant ERR-POOL-ALREADY-EXISTS (err u1003))
(define-constant ERR-INSUFFICIENT-LIQUIDITY (err u1004))
(define-constant ERR-INVALID-AMOUNT (err u1005))
(define-constant ERR-SLIPPAGE-TOO-HIGH (err u1006))
(define-constant ERR-NFT-NOT-OWNED (err u1007))
(define-constant ERR-POOL-PAUSED (err u1008))
(define-constant ERR-INVALID-FEE (err u1009))
(define-constant ERR-ZERO-LIQUIDITY (err u1010))
(define-constant ERR-BRIDGE-PENDING (err u1011))
(define-constant ERR-INVALID-ORACLE (err u1012))
(define-constant ERR-DEADLINE-PASSED (err u1013))

;; Fee constants (in basis points, 1 bp = 0.01%)
(define-constant FEE-DENOMINATOR u10000)
(define-constant DEFAULT-SWAP-FEE u30) ;; 0.3%
(define-constant PROTOCOL-FEE-SHARE u1667) ;; 1/6 of swap fee goes to protocol

;; data vars
(define-data-var pool-nonce uint u0)
(define-data-var protocol-fee-recipient principal CONTRACT-OWNER)
(define-data-var contract-paused bool false)
(define-data-var total-protocol-fees uint u0)

;; data maps

;; Pool configuration and state
(define-map pools
  { pool-id: uint }
  {
    ordinal-token: principal,      ;; Bridged ordinal token (SIP-010)
    nft-derivative: principal,     ;; Stacks NFT derivative (SIP-009)
    lp-token: principal,           ;; LP token for this pool
    ordinal-reserve: uint,         ;; Current ordinal token reserve
    nft-reserve: uint,             ;; Current NFT count in reserve
    swap-fee: uint,                ;; Swap fee in basis points
    is-active: bool,               ;; Pool active status
    total-lp-supply: uint,         ;; Total LP tokens minted
    k-value: uint,                 ;; Constant product (x * y = k)
    creator: principal             ;; Pool creator
  }
)

;; Track NFTs deposited in pools
(define-map pool-nfts
  { pool-id: uint, nft-id: uint }
  { depositor: principal, block-deposited: uint }
)

;; LP positions for each user
(define-map lp-positions
  { pool-id: uint, owner: principal }
  { lp-balance: uint, ordinal-deposited: uint, nft-count-deposited: uint }
)

;; Bridge requests for cross-chain ordinal transfers
(define-map bridge-requests
  { request-id: uint }
  {
    requester: principal,
    ordinal-inscription-id: (buff 64),
    amount: uint,
    status: (string-ascii 20),
    created-at: uint
  }
)

;; Pending swaps with deadlines
(define-map pending-swaps
  { swap-id: uint }
  {
    user: principal,
    pool-id: uint,
    input-amount: uint,
    min-output: uint,
    deadline: uint,
    swap-type: (string-ascii 20)
  }
)

;; Oracle price feeds for ordinals
(define-map oracle-prices
  { ordinal-token: principal }
  { price-usd: uint, last-updated: uint, oracle: principal }
)

(define-data-var bridge-nonce uint u0)
(define-data-var swap-nonce uint u0)

;; public functions

;; Create a new AMM pool for ordinal-NFT swaps
(define-public (create-pool
    (ordinal-token principal)
    (nft-derivative principal)
    (lp-token principal)
    (initial-ordinal-amount uint)
    (initial-nft-count uint)
    (swap-fee uint))
  (let
    (
      (pool-id (var-get pool-nonce))
      (k-initial (* initial-ordinal-amount initial-nft-count))
    )
    ;; Validations
    (asserts! (not (var-get contract-paused)) ERR-POOL-PAUSED)
    (asserts! (> initial-ordinal-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> initial-nft-count u0) ERR-INVALID-AMOUNT)
    (asserts! (<= swap-fee u1000) ERR-INVALID-FEE) ;; Max 10% fee

    ;; Create pool
    (map-set pools
      { pool-id: pool-id }
      {
        ordinal-token: ordinal-token,
        nft-derivative: nft-derivative,
        lp-token: lp-token,
        ordinal-reserve: initial-ordinal-amount,
        nft-reserve: initial-nft-count,
        swap-fee: swap-fee,
        is-active: true,
        total-lp-supply: initial-ordinal-amount, ;; Initial LP = ordinal amount
        k-value: k-initial,
        creator: tx-sender
      }
    )

    ;; Record LP position
    (map-set lp-positions
      { pool-id: pool-id, owner: tx-sender }
      {
        lp-balance: initial-ordinal-amount,
        ordinal-deposited: initial-ordinal-amount,
        nft-count-deposited: initial-nft-count
      }
    )

    ;; Increment nonce
    (var-set pool-nonce (+ pool-id u1))

    (ok pool-id)
  )
)

;; Add liquidity to an existing pool
(define-public (add-liquidity
    (pool-id uint)
    (ordinal-amount uint)
    (nft-ids (list 20 uint))
    (min-lp-tokens uint))
  (let
    (
      (pool (unwrap! (map-get? pools { pool-id: pool-id }) ERR-POOL-NOT-FOUND))
      (nft-count (len nft-ids))
      (current-ordinal (get ordinal-reserve pool))
      (current-nft (get nft-reserve pool))
      (current-lp (get total-lp-supply pool))
      ;; Calculate LP tokens to mint based on proportion
      (lp-from-ordinal (/ (* ordinal-amount current-lp) current-ordinal))
      (lp-from-nft (/ (* nft-count current-lp) current-nft))
      (lp-to-mint (if (< lp-from-ordinal lp-from-nft) lp-from-ordinal lp-from-nft))
      (existing-position (default-to
        { lp-balance: u0, ordinal-deposited: u0, nft-count-deposited: u0 }
        (map-get? lp-positions { pool-id: pool-id, owner: tx-sender })))
    )
    ;; Validations
    (asserts! (get is-active pool) ERR-POOL-PAUSED)
    (asserts! (> ordinal-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> nft-count u0) ERR-INVALID-AMOUNT)
    (asserts! (>= lp-to-mint min-lp-tokens) ERR-SLIPPAGE-TOO-HIGH)

    ;; Update pool reserves
    (map-set pools
      { pool-id: pool-id }
      (merge pool {
        ordinal-reserve: (+ current-ordinal ordinal-amount),
        nft-reserve: (+ current-nft nft-count),
        total-lp-supply: (+ current-lp lp-to-mint),
        k-value: (* (+ current-ordinal ordinal-amount) (+ current-nft nft-count))
      })
    )

    ;; Update user LP position
    (map-set lp-positions
      { pool-id: pool-id, owner: tx-sender }
      {
        lp-balance: (+ (get lp-balance existing-position) lp-to-mint),
        ordinal-deposited: (+ (get ordinal-deposited existing-position) ordinal-amount),
        nft-count-deposited: (+ (get nft-count-deposited existing-position) nft-count)
      }
    )

    (ok lp-to-mint)
  )
)

;; Remove liquidity from a pool
(define-public (remove-liquidity
    (pool-id uint)
    (lp-amount uint)
    (min-ordinal-out uint)
    (min-nft-out uint))
  (let
    (
      (pool (unwrap! (map-get? pools { pool-id: pool-id }) ERR-POOL-NOT-FOUND))
      (position (unwrap! (map-get? lp-positions { pool-id: pool-id, owner: tx-sender }) ERR-ZERO-LIQUIDITY))
      (current-lp (get total-lp-supply pool))
      (share-ratio lp-amount) ;; Simplified: using lp-amount directly
      ;; Calculate proportional share of reserves
      (ordinal-out (/ (* lp-amount (get ordinal-reserve pool)) current-lp))
      (nft-out (/ (* lp-amount (get nft-reserve pool)) current-lp))
    )
    ;; Validations
    (asserts! (>= (get lp-balance position) lp-amount) ERR-INSUFFICIENT-LIQUIDITY)
    (asserts! (>= ordinal-out min-ordinal-out) ERR-SLIPPAGE-TOO-HIGH)
    (asserts! (>= nft-out min-nft-out) ERR-SLIPPAGE-TOO-HIGH)

    ;; Update pool reserves
    (map-set pools
      { pool-id: pool-id }
      (merge pool {
        ordinal-reserve: (- (get ordinal-reserve pool) ordinal-out),
        nft-reserve: (- (get nft-reserve pool) nft-out),
        total-lp-supply: (- current-lp lp-amount),
        k-value: (* (- (get ordinal-reserve pool) ordinal-out) (- (get nft-reserve pool) nft-out))
      })
    )

    ;; Update user position
    (map-set lp-positions
      { pool-id: pool-id, owner: tx-sender }
      {
        lp-balance: (- (get lp-balance position) lp-amount),
        ordinal-deposited: (- (get ordinal-deposited position) ordinal-out),
        nft-count-deposited: (- (get nft-count-deposited position) nft-out)
      }
    )

    (ok { ordinal-amount: ordinal-out, nft-count: nft-out })
  )
)

;; Swap ordinal tokens for NFT derivatives
(define-public (swap-ordinal-for-nft
    (pool-id uint)
    (ordinal-amount uint)
    (min-nft-out uint)
    (deadline uint))
  (let
    (
      (pool (unwrap! (map-get? pools { pool-id: pool-id }) ERR-POOL-NOT-FOUND))
      (fee-amount (/ (* ordinal-amount (get swap-fee pool)) FEE-DENOMINATOR))
      (protocol-fee (/ (* fee-amount PROTOCOL-FEE-SHARE) FEE-DENOMINATOR))
      (amount-after-fee (- ordinal-amount fee-amount))
      (new-ordinal-reserve (+ (get ordinal-reserve pool) amount-after-fee))
      ;; Calculate output using constant product formula: x * y = k
      (nft-out (- (get nft-reserve pool) (/ (get k-value pool) new-ordinal-reserve)))
    )
    ;; Validations
    (asserts! (get is-active pool) ERR-POOL-PAUSED)
    (asserts! (<= stacks-block-height deadline) ERR-DEADLINE-PASSED)
    (asserts! (> ordinal-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= nft-out min-nft-out) ERR-SLIPPAGE-TOO-HIGH)
    (asserts! (> (get nft-reserve pool) nft-out) ERR-INSUFFICIENT-LIQUIDITY)

    ;; Update pool state
    (map-set pools
      { pool-id: pool-id }
      (merge pool {
        ordinal-reserve: (+ (get ordinal-reserve pool) ordinal-amount),
        nft-reserve: (- (get nft-reserve pool) nft-out)
      })
    )

    ;; Track protocol fees
    (var-set total-protocol-fees (+ (var-get total-protocol-fees) protocol-fee))

    (ok { nft-received: nft-out, fee-paid: fee-amount })
  )
)

;; Swap NFT derivatives for ordinal tokens
(define-public (swap-nft-for-ordinal
    (pool-id uint)
    (nft-ids (list 20 uint))
    (min-ordinal-out uint)
    (deadline uint))
  (let
    (
      (pool (unwrap! (map-get? pools { pool-id: pool-id }) ERR-POOL-NOT-FOUND))
      (nft-count (len nft-ids))
      (new-nft-reserve (+ (get nft-reserve pool) nft-count))
      ;; Calculate output using constant product formula
      (gross-ordinal-out (- (get ordinal-reserve pool) (/ (get k-value pool) new-nft-reserve)))
      (fee-amount (/ (* gross-ordinal-out (get swap-fee pool)) FEE-DENOMINATOR))
      (protocol-fee (/ (* fee-amount PROTOCOL-FEE-SHARE) FEE-DENOMINATOR))
      (ordinal-out (- gross-ordinal-out fee-amount))
    )
    ;; Validations
    (asserts! (get is-active pool) ERR-POOL-PAUSED)
    (asserts! (<= stacks-block-height deadline) ERR-DEADLINE-PASSED)
    (asserts! (> nft-count u0) ERR-INVALID-AMOUNT)
    (asserts! (>= ordinal-out min-ordinal-out) ERR-SLIPPAGE-TOO-HIGH)
    (asserts! (> (get ordinal-reserve pool) gross-ordinal-out) ERR-INSUFFICIENT-LIQUIDITY)

    ;; Update pool state
    (map-set pools
      { pool-id: pool-id }
      (merge pool {
        ordinal-reserve: (- (get ordinal-reserve pool) gross-ordinal-out),
        nft-reserve: new-nft-reserve
      })
    )

    ;; Track protocol fees
    (var-set total-protocol-fees (+ (var-get total-protocol-fees) protocol-fee))

    (ok { ordinal-received: ordinal-out, fee-paid: fee-amount })
  )
)

;; Initiate bridge request for Bitcoin ordinals
(define-public (initiate-bridge-request
    (ordinal-inscription-id (buff 64))
    (expected-amount uint))
  (let
    (
      (request-id (var-get bridge-nonce))
    )
    (asserts! (not (var-get contract-paused)) ERR-POOL-PAUSED)
    (asserts! (> expected-amount u0) ERR-INVALID-AMOUNT)

    (map-set bridge-requests
      { request-id: request-id }
      {
        requester: tx-sender,
        ordinal-inscription-id: ordinal-inscription-id,
        amount: expected-amount,
        status: "pending",
        created-at: stacks-block-height
      }
    )

    (var-set bridge-nonce (+ request-id u1))

    (ok request-id)
  )
)

;; Complete bridge request (called by bridge relayer)
(define-public (complete-bridge-request (request-id uint))
  (let
    (
      (request (unwrap! (map-get? bridge-requests { request-id: request-id }) ERR-POOL-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status request) "pending") ERR-BRIDGE-PENDING)

    (map-set bridge-requests
      { request-id: request-id }
      (merge request { status: "completed" })
    )

    (ok true)
  )
)

;; Update oracle price for ordinal token
(define-public (update-oracle-price
    (ordinal-token principal)
    (price-usd uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> price-usd u0) ERR-INVALID-AMOUNT)

    (map-set oracle-prices
      { ordinal-token: ordinal-token }
      { price-usd: price-usd, last-updated: stacks-block-height, oracle: tx-sender }
    )

    (ok true)
  )
)

;; Pause/unpause pool
(define-public (set-pool-status (pool-id uint) (is-active bool))
  (let
    (
      (pool (unwrap! (map-get? pools { pool-id: pool-id }) ERR-POOL-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) (is-eq tx-sender (get creator pool))) ERR-NOT-AUTHORIZED)

    (map-set pools
      { pool-id: pool-id }
      (merge pool { is-active: is-active })
    )

    (ok true)
  )
)

;; Update swap fee for a pool
(define-public (update-swap-fee (pool-id uint) (new-fee uint))
  (let
    (
      (pool (unwrap! (map-get? pools { pool-id: pool-id }) ERR-POOL-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get creator pool)) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee u1000) ERR-INVALID-FEE)

    (map-set pools
      { pool-id: pool-id }
      (merge pool { swap-fee: new-fee })
    )

    (ok true)
  )
)

;; Withdraw protocol fees
(define-public (withdraw-protocol-fees)
  (let
    (
      (fees (var-get total-protocol-fees))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> fees u0) ERR-INVALID-AMOUNT)

    (var-set total-protocol-fees u0)

    (ok fees)
  )
)

;; Emergency pause all operations
(define-public (emergency-pause (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; read only functions

;; Get pool details
(define-read-only (get-pool (pool-id uint))
  (map-get? pools { pool-id: pool-id })
)

;; Get LP position for a user
(define-read-only (get-lp-position (pool-id uint) (owner principal))
  (map-get? lp-positions { pool-id: pool-id, owner: owner })
)

;; Get bridge request details
(define-read-only (get-bridge-request (request-id uint))
  (map-get? bridge-requests { request-id: request-id })
)

;; Get oracle price for ordinal token
(define-read-only (get-oracle-price (ordinal-token principal))
  (map-get? oracle-prices { ordinal-token: ordinal-token })
)

;; Calculate swap output for ordinal -> NFT
(define-read-only (get-ordinal-to-nft-quote (pool-id uint) (ordinal-amount uint))
  (match (map-get? pools { pool-id: pool-id })
    pool
    (let
      (
        (fee-amount (/ (* ordinal-amount (get swap-fee pool)) FEE-DENOMINATOR))
        (amount-after-fee (- ordinal-amount fee-amount))
        (new-ordinal-reserve (+ (get ordinal-reserve pool) amount-after-fee))
        (nft-out (- (get nft-reserve pool) (/ (get k-value pool) new-ordinal-reserve)))
      )
      (ok { nft-out: nft-out, fee: fee-amount })
    )
    ERR-POOL-NOT-FOUND
  )
)

;; Calculate swap output for NFT -> ordinal
(define-read-only (get-nft-to-ordinal-quote (pool-id uint) (nft-count uint))
  (match (map-get? pools { pool-id: pool-id })
    pool
    (let
      (
        (new-nft-reserve (+ (get nft-reserve pool) nft-count))
        (gross-ordinal-out (- (get ordinal-reserve pool) (/ (get k-value pool) new-nft-reserve)))
        (fee-amount (/ (* gross-ordinal-out (get swap-fee pool)) FEE-DENOMINATOR))
        (ordinal-out (- gross-ordinal-out fee-amount))
      )
      (ok { ordinal-out: ordinal-out, fee: fee-amount })
    )
    ERR-POOL-NOT-FOUND
  )
)

;; Get current pool reserves
(define-read-only (get-reserves (pool-id uint))
  (match (map-get? pools { pool-id: pool-id })
    pool
    (ok { ordinal-reserve: (get ordinal-reserve pool), nft-reserve: (get nft-reserve pool) })
    ERR-POOL-NOT-FOUND
  )
)

;; Get total number of pools
(define-read-only (get-pool-count)
  (var-get pool-nonce)
)

;; Get protocol fee recipient
(define-read-only (get-protocol-fee-recipient)
  (var-get protocol-fee-recipient)
)

;; Get total accumulated protocol fees
(define-read-only (get-total-protocol-fees)
  (var-get total-protocol-fees)
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Calculate price impact for a swap
(define-read-only (get-price-impact (pool-id uint) (ordinal-amount uint) (is-buy bool))
  (match (map-get? pools { pool-id: pool-id })
    pool
    (let
      (
        (current-price (/ (* (get ordinal-reserve pool) u1000000) (get nft-reserve pool)))
        (new-ordinal (if is-buy
          (+ (get ordinal-reserve pool) ordinal-amount)
          (- (get ordinal-reserve pool) ordinal-amount)))
        (new-nft (/ (get k-value pool) new-ordinal))
        (new-price (/ (* new-ordinal u1000000) new-nft))
        (impact (if (> new-price current-price)
          (/ (* (- new-price current-price) u10000) current-price)
          (/ (* (- current-price new-price) u10000) current-price)))
      )
      (ok { price-impact-bps: impact, current-price: current-price, new-price: new-price })
    )
    ERR-POOL-NOT-FOUND
  )
)

;; private functions

;; Calculate minimum of two values
(define-private (min (a uint) (b uint))
  (if (< a b) a b)
)

;; Calculate square root (Babylonian method using fold)
(define-private (sqrt (n uint))
  (if (<= n u1)
    n
    (get result (fold sqrt-step
      (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15)
      { n: n, result: (/ (+ n u1) u2) }
    ))
  )
)

(define-private (sqrt-step (i uint) (state { n: uint, result: uint }))
  (let
    (
      (n (get n state))
      (x (get result state))
      (x1 (/ (+ x (/ n x)) u2))
    )
    (if (>= x1 x)
      state
      { n: n, result: x1 }
    )
  )
)
