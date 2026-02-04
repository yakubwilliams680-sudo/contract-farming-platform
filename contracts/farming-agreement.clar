;; Contract Farming Agreement Platform
;; A decentralized platform for automating farming contracts between farmers and processors
;; with built-in payment automation and delivery verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-already-exists (err u106))
(define-constant err-invalid-quality (err u107))
(define-constant err-milestone-not-found (err u108))
(define-constant err-already-verified (err u109))
(define-constant err-dispute-active (err u110))
(define-constant err-invalid-milestone (err u111))
(define-constant err-payment-failed (err u112))
(define-constant err-escrow-insufficient (err u113))

;; Platform fee (2%)
(define-constant platform-fee-percentage u2)
(define-constant fee-denominator u100)

;; Data Variables
(define-data-var agreement-nonce uint u0)
(define-data-var milestone-nonce uint u0)
(define-data-var delivery-nonce uint u0)
(define-data-var platform-admin principal tx-sender)
(define-data-var total-platform-fees uint u0)

;; Agreement status codes
(define-constant status-draft u0)
(define-constant status-active u1)
(define-constant status-completed u2)
(define-constant status-disputed u3)
(define-constant status-cancelled u4)

;; Data Maps
(define-map agreements
  uint
  {
    farmer: principal,
    processor: principal,
    crop-type: (string-ascii 50),
    total-quantity: uint,
    price-per-unit: uint,
    total-value: uint,
    quality-threshold: uint,
    start-block: uint,
    end-block: uint,
    status: uint,
    escrow-balance: uint,
    total-paid: uint,
    created-at: uint
  }
)

(define-map milestones
  uint
  {
    agreement-id: uint,
    milestone-number: uint,
    expected-quantity: uint,
    expected-delivery-block: uint,
    delivered-quantity: uint,
    actual-delivery-block: uint,
    quality-score: uint,
    payment-amount: uint,
    is-verified: bool,
    verified-by: (optional principal)
  }
)

(define-map deliveries
  uint
  {
    milestone-id: uint,
    agreement-id: uint,
    delivered-quantity: uint,
    quality-score: uint,
    delivery-block: uint,
    verified-by: principal,
    payment-released: uint,
    notes: (string-ascii 200)
  }
)

(define-map agreement-milestones
  uint
  (list 50 uint)
)

(define-map disputes
  uint
  {
    raised-by: principal,
    reason: (string-ascii 500),
    raised-at: uint,
    resolved: bool,
    resolution: (optional (string-ascii 500))
  }
)

(define-map user-agreements
  principal
  (list 100 uint)
)

;; Private Functions
(define-private (calculate-platform-fee (amount uint))
  (/ (* amount platform-fee-percentage) fee-denominator)
)

(define-private (calculate-payment-amount (quantity uint) (price-per-unit uint) (quality-score uint) (quality-threshold uint))
  (let
    (
      (base-payment (* quantity price-per-unit))
      (quality-adjustment (if (>= quality-score quality-threshold)
        u100
        (/ (* quality-score u100) quality-threshold)
      ))
    )
    (/ (* base-payment quality-adjustment) u100)
  )
)

(define-private (add-agreement-to-user (user principal) (agreement-id uint))
  (let
    (
      (current-list (default-to (list) (map-get? user-agreements user)))
    )
    (map-set user-agreements user (unwrap-panic (as-max-len? (append current-list agreement-id) u100)))
  )
)

(define-private (add-milestone-to-agreement (agreement-id uint) (milestone-id uint))
  (let
    (
      (current-list (default-to (list) (map-get? agreement-milestones agreement-id)))
    )
    (map-set agreement-milestones agreement-id (unwrap-panic (as-max-len? (append current-list milestone-id) u50)))
  )
)

;; Read-Only Functions
(define-read-only (get-agreement (agreement-id uint))
  (map-get? agreements agreement-id)
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones milestone-id)
)

(define-read-only (get-delivery (delivery-id uint))
  (map-get? deliveries delivery-id)
)

(define-read-only (get-agreement-milestones (agreement-id uint))
  (map-get? agreement-milestones agreement-id)
)

(define-read-only (get-user-agreements (user principal))
  (map-get? user-agreements user)
)

(define-read-only (get-dispute (agreement-id uint))
  (map-get? disputes agreement-id)
)

(define-read-only (get-platform-admin)
  (var-get platform-admin)
)

(define-read-only (get-total-platform-fees)
  (var-get total-platform-fees)
)

(define-read-only (get-agreement-nonce)
  (var-get agreement-nonce)
)

(define-read-only (calculate-expected-payment (quantity uint) (price-per-unit uint) (quality-score uint) (quality-threshold uint))
  (ok (calculate-payment-amount quantity price-per-unit quality-score quality-threshold))
)

;; Public Functions
(define-public (create-agreement
  (processor principal)
  (crop-type (string-ascii 50))
  (total-quantity uint)
  (price-per-unit uint)
  (quality-threshold uint)
  (duration-blocks uint)
)
  (let
    (
      (agreement-id (+ (var-get agreement-nonce) u1))
      (total-value (* total-quantity price-per-unit))
      (farmer tx-sender)
    )
    (asserts! (> total-quantity u0) err-invalid-amount)
    (asserts! (> price-per-unit u0) err-invalid-amount)
    (asserts! (<= quality-threshold u100) err-invalid-quality)
    (asserts! (> quality-threshold u0) err-invalid-quality)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    
    (map-set agreements agreement-id {
      farmer: farmer,
      processor: processor,
      crop-type: crop-type,
      total-quantity: total-quantity,
      price-per-unit: price-per-unit,
      total-value: total-value,
      quality-threshold: quality-threshold,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height duration-blocks),
      status: status-draft,
      escrow-balance: u0,
      total-paid: u0,
      created-at: stacks-block-height
    })
    
    (add-agreement-to-user farmer agreement-id)
    (add-agreement-to-user processor agreement-id)
    (var-set agreement-nonce agreement-id)
    (ok agreement-id)
  )
)

(define-public (add-milestone
  (agreement-id uint)
  (expected-quantity uint)
  (expected-delivery-block uint)
)
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (milestone-id (+ (var-get milestone-nonce) u1))
      (existing-milestones (default-to (list) (map-get? agreement-milestones agreement-id)))
      (milestone-count (+ (len existing-milestones) u1))
    )
    (asserts! (or (is-eq tx-sender (get farmer agreement)) (is-eq tx-sender (get processor agreement))) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-draft) err-invalid-status)
    (asserts! (> expected-quantity u0) err-invalid-amount)
    (asserts! (> expected-delivery-block stacks-block-height) err-invalid-milestone)
    (asserts! (<= expected-delivery-block (get end-block agreement)) err-invalid-milestone)
    
    (map-set milestones milestone-id {
      agreement-id: agreement-id,
      milestone-number: milestone-count,
      expected-quantity: expected-quantity,
      expected-delivery-block: expected-delivery-block,
      delivered-quantity: u0,
      actual-delivery-block: u0,
      quality-score: u0,
      payment-amount: u0,
      is-verified: false,
      verified-by: none
    })
    
    (add-milestone-to-agreement agreement-id milestone-id)
    (var-set milestone-nonce milestone-id)
    (ok milestone-id)
  )
)

(define-public (fund-escrow (agreement-id uint) (amount uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (processor (get processor agreement))
    )
    (asserts! (is-eq tx-sender processor) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set agreements agreement-id
      (merge agreement { escrow-balance: (+ (get escrow-balance agreement) amount) })
    )
    (ok true)
  )
)

(define-public (activate-agreement (agreement-id uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (processor (get processor agreement))
    )
    (asserts! (is-eq tx-sender processor) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-draft) err-invalid-status)
    (asserts! (>= (get escrow-balance agreement) (get total-value agreement)) err-insufficient-funds)
    
    (map-set agreements agreement-id
      (merge agreement { status: status-active })
    )
    (ok true)
  )
)

(define-public (verify-delivery
  (milestone-id uint)
  (delivered-quantity uint)
  (quality-score uint)
  (notes (string-ascii 200))
)
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) err-milestone-not-found))
      (agreement-id (get agreement-id milestone))
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (processor (get processor agreement))
      (delivery-id (+ (var-get delivery-nonce) u1))
      (payment-amount (calculate-payment-amount delivered-quantity (get price-per-unit agreement) quality-score (get quality-threshold agreement)))
    )
    (asserts! (is-eq tx-sender processor) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-active) err-invalid-status)
    (asserts! (not (get is-verified milestone)) err-already-verified)
    (asserts! (> delivered-quantity u0) err-invalid-amount)
    (asserts! (<= quality-score u100) err-invalid-quality)
    
    (map-set milestones milestone-id
      (merge milestone {
        delivered-quantity: delivered-quantity,
        actual-delivery-block: stacks-block-height,
        quality-score: quality-score,
        payment-amount: payment-amount,
        is-verified: true,
        verified-by: (some tx-sender)
      })
    )
    
    (map-set deliveries delivery-id {
      milestone-id: milestone-id,
      agreement-id: agreement-id,
      delivered-quantity: delivered-quantity,
      quality-score: quality-score,
      delivery-block: stacks-block-height,
      verified-by: tx-sender,
      payment-released: payment-amount,
      notes: notes
    })
    
    (var-set delivery-nonce delivery-id)
    (ok delivery-id)
  )
)

(define-public (release-payment (milestone-id uint))
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) err-milestone-not-found))
      (agreement-id (get agreement-id milestone))
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (farmer (get farmer agreement))
      (payment-amount (get payment-amount milestone))
      (platform-fee (calculate-platform-fee payment-amount))
      (farmer-payment (- payment-amount platform-fee))
    )
    (asserts! (get is-verified milestone) err-invalid-status)
    (asserts! (is-eq (get status agreement) status-active) err-invalid-status)
    (asserts! (>= (get escrow-balance agreement) payment-amount) err-escrow-insufficient)
    (asserts! (is-none (map-get? disputes agreement-id)) err-dispute-active)
    
    (try! (as-contract (stx-transfer? farmer-payment tx-sender farmer)))
    (try! (as-contract (stx-transfer? platform-fee tx-sender (var-get platform-admin))))
    
    (map-set agreements agreement-id
      (merge agreement {
        escrow-balance: (- (get escrow-balance agreement) payment-amount),
        total-paid: (+ (get total-paid agreement) payment-amount)
      })
    )
    
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    (ok farmer-payment)
  )
)

(define-public (raise-dispute (agreement-id uint) (reason (string-ascii 500)))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get farmer agreement)) (is-eq tx-sender (get processor agreement))) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-active) err-invalid-status)
    (asserts! (is-none (map-get? disputes agreement-id)) err-already-exists)
    
    (map-set disputes agreement-id {
      raised-by: tx-sender,
      reason: reason,
      raised-at: stacks-block-height,
      resolved: false,
      resolution: none
    })
    
    (map-set agreements agreement-id
      (merge agreement { status: status-disputed })
    )
    (ok true)
  )
)

(define-public (resolve-dispute (agreement-id uint) (resolution (string-ascii 500)) (new-status uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (dispute (unwrap! (map-get? disputes agreement-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (var-get platform-admin)) err-owner-only)
    (asserts! (is-eq (get status agreement) status-disputed) err-invalid-status)
    (asserts! (not (get resolved dispute)) err-invalid-status)
    
    (map-set disputes agreement-id
      (merge dispute {
        resolved: true,
        resolution: (some resolution)
      })
    )
    
    (map-set agreements agreement-id
      (merge agreement { status: new-status })
    )
    (ok true)
  )
)

(define-public (cancel-agreement (agreement-id uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (processor (get processor agreement))
      (escrow-balance (get escrow-balance agreement))
    )
    (asserts! (or (is-eq tx-sender (get farmer agreement)) (is-eq tx-sender processor)) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-draft) err-invalid-status)
    
    (if (> escrow-balance u0)
      (try! (as-contract (stx-transfer? escrow-balance tx-sender processor)))
      true
    )
    
    (map-set agreements agreement-id
      (merge agreement {
        status: status-cancelled,
        escrow-balance: u0
      })
    )
    (ok true)
  )
)

(define-public (complete-agreement (agreement-id uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (processor (get processor agreement))
      (remaining-escrow (get escrow-balance agreement))
    )
    (asserts! (is-eq tx-sender processor) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-active) err-invalid-status)
    
    (if (> remaining-escrow u0)
      (try! (as-contract (stx-transfer? remaining-escrow tx-sender processor)))
      true
    )
    
    (map-set agreements agreement-id
      (merge agreement {
        status: status-completed,
        escrow-balance: u0
      })
    )
    (ok true)
  )
)

(define-public (update-platform-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get platform-admin)) err-owner-only)
    (var-set platform-admin new-admin)
    (ok true)
  )
)

(define-public (withdraw-platform-fees (amount uint))
  (let
    (
      (admin (var-get platform-admin))
      (available-fees (var-get total-platform-fees))
    )
    (asserts! (is-eq tx-sender admin) err-owner-only)
    (asserts! (<= amount available-fees) err-insufficient-funds)
    
    (var-set total-platform-fees (- available-fees amount))
    (ok true)
  )
)

;; title: farming-agreement
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

