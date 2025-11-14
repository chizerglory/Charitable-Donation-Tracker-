;; Charitable Donation Tracker Smart Contract
;; A decentralized system for tracking charitable donations with transparency

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-charity-inactive (err u105))
(define-constant err-invalid-params (err u106))

;; Data Variables
(define-data-var charity-nonce uint u0)
(define-data-var donation-nonce uint u0)
(define-data-var total-donations-amount uint u0)

;; Data Maps
;; Charity registration details
(define-map charities
  { charity-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    wallet: principal,
    total-received: uint,
    donation-count: uint,
    is-active: bool,
    registered-at: uint
  }
)

;; Charity lookup by wallet address
(define-map charity-by-wallet
  { wallet: principal }
  { charity-id: uint }
)

;; Individual donation records
(define-map donations
  { donation-id: uint }
  {
    donor: principal,
    charity-id: uint,
    amount: uint,
    message: (optional (string-ascii 200)),
    timestamp: uint,
    is-anonymous: bool
  }
)

;; Track donations by donor
(define-map donor-donations
  { donor: principal, index: uint }
  { donation-id: uint }
)

(define-map donor-donation-count
  { donor: principal }
  { count: uint }
)

;; Track donations by charity
(define-map charity-donations
  { charity-id: uint, index: uint }
  { donation-id: uint }
)

;; Donor statistics
(define-map donor-stats
  { donor: principal }
  {
    total-donated: uint,
    donation-count: uint,
    charities-supported: uint
  }
)

;; Track which charities a donor has supported
(define-map donor-charity-relationship
  { donor: principal, charity-id: uint }
  { has-donated: bool, total-amount: uint }
)

;; Read-only functions

;; Get charity details
(define-read-only (get-charity (charity-id uint))
  (map-get? charities { charity-id: charity-id })
)

;; Get charity by wallet address
(define-read-only (get-charity-by-wallet (wallet principal))
  (match (map-get? charity-by-wallet { wallet: wallet })
    charity-data (get-charity (get charity-id charity-data))
    none
  )
)

;; Get donation details
(define-read-only (get-donation (donation-id uint))
  (map-get? donations { donation-id: donation-id })
)

;; Get donor statistics
(define-read-only (get-donor-stats (donor principal))
  (match (map-get? donor-stats { donor: donor })
    stats (some stats)
    (some {
      total-donated: u0,
      donation-count: u0,
      charities-supported: u0
    })
  )
)

;; Get total donations amount across all charities
(define-read-only (get-total-donations)
  (var-get total-donations-amount)
)

;; Get current charity nonce
(define-read-only (get-charity-count)
  (var-get charity-nonce)
)

;; Get current donation nonce
(define-read-only (get-donation-count)
  (var-get donation-nonce)
)

;; Get donation by donor and index
(define-read-only (get-donor-donation (donor principal) (index uint))
  (match (map-get? donor-donations { donor: donor, index: index })
    donation-ref (get-donation (get donation-id donation-ref))
    none
  )
)

;; Get donation by charity and index
(define-read-only (get-charity-donation (charity-id uint) (index uint))
  (match (map-get? charity-donations { charity-id: charity-id, index: index })
    donation-ref (get-donation (get donation-id donation-ref))
    none
  )
)

;; Get donor's total donations to a specific charity
(define-read-only (get-donor-charity-total (donor principal) (charity-id uint))
  (match (map-get? donor-charity-relationship { donor: donor, charity-id: charity-id })
    relationship (some (get total-amount relationship))
    (some u0)
  )
)

;; Get donor donation count
(define-read-only (get-donor-donation-count (donor principal))
  (match (map-get? donor-donation-count { donor: donor })
    data (get count data)
    u0
  )
)

;; Public functions

;; Register a new charity
(define-public (register-charity (name (string-ascii 100)) 
                                 (description (string-ascii 500))
                                 (wallet principal))
  (let
    (
      (charity-id (var-get charity-nonce))
      (current-nonce (var-get donation-nonce))
    )
    ;; Check if wallet is already registered
    (asserts! (is-none (map-get? charity-by-wallet { wallet: wallet })) err-already-exists)
    
    ;; Register charity
    (map-set charities
      { charity-id: charity-id }
      {
        name: name,
        description: description,
        wallet: wallet,
        total-received: u0,
        donation-count: u0,
        is-active: true,
        registered-at: current-nonce
      }
    )
    
    ;; Map wallet to charity-id
    (map-set charity-by-wallet
      { wallet: wallet }
      { charity-id: charity-id }
    )
    
    ;; Increment charity nonce
    (var-set charity-nonce (+ charity-id u1))
    
    (ok charity-id)
  )
)

;; Update charity status (only charity owner can deactivate)
(define-public (update-charity-status (charity-id uint) (is-active bool))
  (let
    (
      (charity (unwrap! (get-charity charity-id) err-not-found))
    )
    ;; Only charity wallet can update status
    (asserts! (is-eq tx-sender (get wallet charity)) err-unauthorized)
    
    ;; Update charity status
    (map-set charities
      { charity-id: charity-id }
      (merge charity { is-active: is-active })
    )
    
    (ok true)
  )
)

;; Make a donation
(define-public (donate (charity-id uint) 
                       (amount uint) 
                       (message (optional (string-ascii 200)))
                       (is-anonymous bool))
  (let
    (
      (charity (unwrap! (get-charity charity-id) err-not-found))
      (donation-id (var-get donation-nonce))
      (donor-count (get-donor-donation-count tx-sender))
      (charity-donation-count (get donation-count charity))
    )
    ;; Validate donation amount
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Check if charity is active
    (asserts! (get is-active charity) err-charity-inactive)
    
    ;; Transfer STX to charity
    (try! (stx-transfer? amount tx-sender (get wallet charity)))
    
    ;; Record donation
    (map-set donations
      { donation-id: donation-id }
      {
        donor: tx-sender,
        charity-id: charity-id,
        amount: amount,
        message: message,
        timestamp: donation-id,
        is-anonymous: is-anonymous
      }
    )
    
    ;; Add to donor's donation list
    (map-set donor-donations
      { donor: tx-sender, index: donor-count }
      { donation-id: donation-id }
    )
    
    ;; Update donor donation count
    (map-set donor-donation-count
      { donor: tx-sender }
      { count: (+ donor-count u1) }
    )
    
    ;; Add to charity's donation list
    (map-set charity-donations
      { charity-id: charity-id, index: charity-donation-count }
      { donation-id: donation-id }
    )
    
    ;; Update charity statistics
    (map-set charities
      { charity-id: charity-id }
      (merge charity {
        total-received: (+ (get total-received charity) amount),
        donation-count: (+ charity-donation-count u1)
      })
    )
    
    ;; Update donor statistics
    (update-donor-stats tx-sender charity-id amount)
    
    ;; Update total donations
    (var-set total-donations-amount (+ (var-get total-donations-amount) amount))
    
    ;; Increment donation nonce
    (var-set donation-nonce (+ donation-id u1))
    
    (ok donation-id)
  )
)

;; Private functions

;; Update donor statistics
(define-private (update-donor-stats (donor principal) (charity-id uint) (amount uint))
  (let
    (
      (current-stats (default-to 
        {
          total-donated: u0,
          donation-count: u0,
          charities-supported: u0
        }
        (map-get? donor-stats { donor: donor })
      ))
      (relationship (map-get? donor-charity-relationship { donor: donor, charity-id: charity-id }))
      (is-new-charity (is-none relationship))
    )
    ;; Update donor-charity relationship
    (map-set donor-charity-relationship
      { donor: donor, charity-id: charity-id }
      {
        has-donated: true,
        total-amount: (+ 
          amount 
          (default-to u0 (get total-amount relationship))
        )
      }
    )
    
    ;; Update donor stats
    (map-set donor-stats
      { donor: donor }
      {
        total-donated: (+ (get total-donated current-stats) amount),
        donation-count: (+ (get donation-count current-stats) u1),
        charities-supported: (if is-new-charity 
          (+ (get charities-supported current-stats) u1)
          (get charities-supported current-stats)
        )
      }
    )
    
    true
  )
)