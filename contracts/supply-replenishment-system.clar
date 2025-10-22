;; Supply Replenishment System Contract
;; Track soap and paper towel usage, automate restocking alerts, and manage inventory

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-invalid-amount (err u303))
(define-constant err-insufficient-stock (err u304))

;; Threshold levels for alerts
(define-constant low-soap-threshold u20)
(define-constant low-towel-threshold u30)
(define-constant critical-soap-threshold u10)
(define-constant critical-towel-threshold u15)

;; Data Variables
(define-data-var supply-order-counter uint u0)
(define-data-var donation-counter uint u0)
(define-data-var usage-log-counter uint u0)

;; Data Maps
(define-map facility-inventory
  uint
  {
    soap-stock: uint,
    towel-stock: uint,
    last-restocked: uint,
    total-soap-used: uint,
    total-towels-used: uint,
    alert-active: bool,
    managed-by: principal
  }
)

(define-map supply-orders
  uint
  {
    facility-id: uint,
    soap-quantity: uint,
    towel-quantity: uint,
    ordered-by: principal,
    ordered-at: uint,
    status: (string-ascii 20),
    delivered-at: (optional uint),
    supplier: (optional principal)
  }
)

(define-map facility-orders
  uint
  (list 100 uint)
)

(define-map supply-donations
  uint
  {
    donor: principal,
    facility-id: uint,
    soap-quantity: uint,
    towel-quantity: uint,
    donated-at: uint,
    acknowledged: bool
  }
)

(define-map donor-history
  principal
  (list 100 uint)
)

(define-map usage-logs
  uint
  {
    facility-id: uint,
    soap-used: uint,
    towels-used: uint,
    logged-by: principal,
    logged-at: uint,
    notes: (string-ascii 100)
  }
)

(define-map facility-usage
  uint
  (list 200 uint)
)

(define-map authorized-managers
  principal
  bool
)

;; Read-Only Functions

(define-read-only (get-inventory (facility-id uint))
  (ok (map-get? facility-inventory facility-id))
)

(define-read-only (get-soap-stock (facility-id uint))
  (match (map-get? facility-inventory facility-id)
    inventory (ok (get soap-stock inventory))
    (err err-not-found)
  )
)

(define-read-only (get-towel-stock (facility-id uint))
  (match (map-get? facility-inventory facility-id)
    inventory (ok (get towel-stock inventory))
    (err err-not-found)
  )
)

(define-read-only (needs-restocking (facility-id uint))
  (match (map-get? facility-inventory facility-id)
    inventory
      (ok (or
        (<= (get soap-stock inventory) low-soap-threshold)
        (<= (get towel-stock inventory) low-towel-threshold)
      ))
    (err err-not-found)
  )
)

(define-read-only (is-critical-level (facility-id uint))
  (match (map-get? facility-inventory facility-id)
    inventory
      (ok (or
        (<= (get soap-stock inventory) critical-soap-threshold)
        (<= (get towel-stock inventory) critical-towel-threshold)
      ))
    (err err-not-found)
  )
)

(define-read-only (get-supply-order (order-id uint))
  (ok (map-get? supply-orders order-id))
)

(define-read-only (get-facility-orders (facility-id uint))
  (ok (default-to (list) (map-get? facility-orders facility-id)))
)

(define-read-only (get-donation (donation-id uint))
  (ok (map-get? supply-donations donation-id))
)

(define-read-only (get-donor-donations (donor principal))
  (ok (default-to (list) (map-get? donor-history donor)))
)

(define-read-only (get-usage-log (log-id uint))
  (ok (map-get? usage-logs log-id))
)

(define-read-only (get-facility-usage-logs (facility-id uint))
  (ok (default-to (list) (map-get? facility-usage facility-id)))
)

(define-read-only (is-authorized-manager (manager principal))
  (ok (default-to false (map-get? authorized-managers manager)))
)

;; Public Functions

(define-public (authorize-manager (manager principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-managers manager true)
    (ok true)
  )
)

(define-public (initialize-inventory (facility-id uint) (manager principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? facility-inventory facility-id)) err-invalid-amount)
    
    (map-set facility-inventory facility-id {
      soap-stock: u100,
      towel-stock: u100,
      last-restocked: stacks-block-height,
      total-soap-used: u0,
      total-towels-used: u0,
      alert-active: false,
      managed-by: manager
    })
    (ok true)
  )
)

(define-public (record-usage
  (facility-id uint)
  (soap-used uint)
  (towels-used uint)
  (notes (string-ascii 100))
)
  (let
    (
      (inventory (unwrap! (map-get? facility-inventory facility-id) err-not-found))
      (new-log-id (+ (var-get usage-log-counter) u1))
      (new-soap-stock (- (get soap-stock inventory) soap-used))
      (new-towel-stock (- (get towel-stock inventory) towels-used))
    )
    (asserts! (default-to false (map-get? authorized-managers tx-sender)) err-unauthorized)
    (asserts! (>= (get soap-stock inventory) soap-used) err-insufficient-stock)
    (asserts! (>= (get towel-stock inventory) towels-used) err-insufficient-stock)
    
    (map-set usage-logs new-log-id {
      facility-id: facility-id,
      soap-used: soap-used,
      towels-used: towels-used,
      logged-by: tx-sender,
      logged-at: stacks-block-height,
      notes: notes
    })
    
    (let
      (
        (usage-list (default-to (list) (map-get? facility-usage facility-id)))
      )
      (map-set facility-usage facility-id
        (unwrap-panic (as-max-len? (append usage-list new-log-id) u200))
      )
    )
    
    (map-set facility-inventory facility-id
      (merge inventory {
        soap-stock: new-soap-stock,
        towel-stock: new-towel-stock,
        total-soap-used: (+ (get total-soap-used inventory) soap-used),
        total-towels-used: (+ (get total-towels-used inventory) towels-used),
        alert-active: (or
          (<= new-soap-stock low-soap-threshold)
          (<= new-towel-stock low-towel-threshold)
        )
      })
    )
    
    (var-set usage-log-counter new-log-id)
    (ok new-log-id)
  )
)

(define-public (create-supply-order
  (facility-id uint)
  (soap-quantity uint)
  (towel-quantity uint)
)
  (let
    (
      (inventory (unwrap! (map-get? facility-inventory facility-id) err-not-found))
      (new-order-id (+ (var-get supply-order-counter) u1))
    )
    (asserts! (is-eq tx-sender (get managed-by inventory)) err-unauthorized)
    
    (map-set supply-orders new-order-id {
      facility-id: facility-id,
      soap-quantity: soap-quantity,
      towel-quantity: towel-quantity,
      ordered-by: tx-sender,
      ordered-at: stacks-block-height,
      status: "pending",
      delivered-at: none,
      supplier: none
    })
    
    (let
      (
        (order-list (default-to (list) (map-get? facility-orders facility-id)))
      )
      (map-set facility-orders facility-id
        (unwrap-panic (as-max-len? (append order-list new-order-id) u100))
      )
    )
    
    (var-set supply-order-counter new-order-id)
    (ok new-order-id)
  )
)

(define-public (fulfill-order (order-id uint) (supplier principal))
  (let
    (
      (order (unwrap! (map-get? supply-orders order-id) err-not-found))
      (inventory (unwrap! (map-get? facility-inventory (get facility-id order)) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set supply-orders order-id
      (merge order {
        status: "delivered",
        delivered-at: (some stacks-block-height),
        supplier: (some supplier)
      })
    )
    
    (map-set facility-inventory (get facility-id order)
      (merge inventory {
        soap-stock: (+ (get soap-stock inventory) (get soap-quantity order)),
        towel-stock: (+ (get towel-stock inventory) (get towel-quantity order)),
        last-restocked: stacks-block-height,
        alert-active: false
      })
    )
    
    (ok true)
  )
)

(define-public (donate-supplies
  (facility-id uint)
  (soap-quantity uint)
  (towel-quantity uint)
)
  (let
    (
      (inventory (unwrap! (map-get? facility-inventory facility-id) err-not-found))
      (new-donation-id (+ (var-get donation-counter) u1))
    )
    (map-set supply-donations new-donation-id {
      donor: tx-sender,
      facility-id: facility-id,
      soap-quantity: soap-quantity,
      towel-quantity: towel-quantity,
      donated-at: stacks-block-height,
      acknowledged: false
    })
    
    (let
      (
        (donation-list (default-to (list) (map-get? donor-history tx-sender)))
      )
      (map-set donor-history tx-sender
        (unwrap-panic (as-max-len? (append donation-list new-donation-id) u100))
      )
    )
    
    (map-set facility-inventory facility-id
      (merge inventory {
        soap-stock: (+ (get soap-stock inventory) soap-quantity),
        towel-stock: (+ (get towel-stock inventory) towel-quantity),
        last-restocked: stacks-block-height,
        alert-active: false
      })
    )
    
    (var-set donation-counter new-donation-id)
    (ok new-donation-id)
  )
)

(define-public (acknowledge-donation (donation-id uint))
  (let
    (
      (donation (unwrap! (map-get? supply-donations donation-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set supply-donations donation-id
      (merge donation {
        acknowledged: true
      })
    )
    (ok true)
  )
)

;; title: supply-replenishment-system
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

