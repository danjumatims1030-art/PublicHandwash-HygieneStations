;; Handwash Facility Registry Contract
;; Track handwashing stations with water availability, soap levels, and accessibility features

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-data (err u104))

;; Data Variables
(define-data-var facility-counter uint u0)

;; Data Maps
(define-map facilities
  uint
  {
    name: (string-ascii 100),
    location: (string-ascii 200),
    latitude: int,
    longitude: int,
    operator: principal,
    water-available: bool,
    soap-level: uint,
    paper-towel-count: uint,
    wheelchair-accessible: bool,
    operational: bool,
    registered-at: uint,
    last-updated: uint
  }
)

(define-map facility-operators
  principal
  (list 50 uint)
)

(define-map facility-maintenance-log
  uint
  (list 100 {
    timestamp: uint,
    action: (string-ascii 50),
    performed-by: principal
  })
)

;; Read-Only Functions

(define-read-only (get-facility (facility-id uint))
  (ok (map-get? facilities facility-id))
)

(define-read-only (get-facility-count)
  (ok (var-get facility-counter))
)

(define-read-only (get-operator-facilities (operator principal))
  (ok (default-to (list) (map-get? facility-operators operator)))
)

(define-read-only (is-facility-operational (facility-id uint))
  (match (map-get? facilities facility-id)
    facility (ok (get operational facility))
    (err err-not-found)
  )
)

(define-read-only (get-soap-level (facility-id uint))
  (match (map-get? facilities facility-id)
    facility (ok (get soap-level facility))
    (err err-not-found)
  )
)

(define-read-only (check-water-availability (facility-id uint))
  (match (map-get? facilities facility-id)
    facility (ok (get water-available facility))
    (err err-not-found)
  )
)

(define-read-only (is-accessible (facility-id uint))
  (match (map-get? facilities facility-id)
    facility (ok (get wheelchair-accessible facility))
    (err err-not-found)
  )
)

(define-read-only (get-maintenance-log (facility-id uint))
  (ok (default-to (list) (map-get? facility-maintenance-log facility-id)))
)

;; Public Functions

(define-public (register-facility
  (name (string-ascii 100))
  (location (string-ascii 200))
  (latitude int)
  (longitude int)
  (wheelchair-accessible bool)
)
  (let
    (
      (new-id (+ (var-get facility-counter) u1))
      (operator tx-sender)
    )
    (asserts! (> (len name) u0) err-invalid-data)
    (asserts! (> (len location) u0) err-invalid-data)
    
    (map-set facilities new-id {
      name: name,
      location: location,
      latitude: latitude,
      longitude: longitude,
      operator: operator,
      water-available: true,
      soap-level: u100,
      paper-towel-count: u100,
      wheelchair-accessible: wheelchair-accessible,
      operational: true,
      registered-at: stacks-block-height,
      last-updated: stacks-block-height
    })
    
    (var-set facility-counter new-id)
    
    (let
      (
        (operator-facilities (default-to (list) (map-get? facility-operators operator)))
      )
      (map-set facility-operators operator (unwrap-panic (as-max-len? (append operator-facilities new-id) u50)))
    )
    
    (ok new-id)
  )
)

(define-public (update-water-status (facility-id uint) (available bool))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator facility)) err-unauthorized)
    
    (map-set facilities facility-id
      (merge facility {
        water-available: available,
        last-updated: stacks-block-height
      })
    )
    
    (add-maintenance-record facility-id "Water status updated")
    (ok true)
  )
)

(define-public (update-soap-level (facility-id uint) (level uint))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator facility)) err-unauthorized)
    (asserts! (<= level u100) err-invalid-data)
    
    (map-set facilities facility-id
      (merge facility {
        soap-level: level,
        last-updated: stacks-block-height
      })
    )
    
    (add-maintenance-record facility-id "Soap level updated")
    (ok true)
  )
)

(define-public (update-towel-count (facility-id uint) (count uint))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator facility)) err-unauthorized)
    
    (map-set facilities facility-id
      (merge facility {
        paper-towel-count: count,
        last-updated: stacks-block-height
      })
    )
    
    (add-maintenance-record facility-id "Towel count updated")
    (ok true)
  )
)

(define-public (set-operational-status (facility-id uint) (status bool))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator facility)) err-unauthorized)
    
    (map-set facilities facility-id
      (merge facility {
        operational: status,
        last-updated: stacks-block-height
      })
    )
    
    (add-maintenance-record facility-id "Operational status changed")
    (ok true)
  )
)

(define-public (transfer-facility (facility-id uint) (new-operator principal))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-not-found))
      (current-operator (get operator facility))
    )
    (asserts! (is-eq tx-sender current-operator) err-unauthorized)
    
    (map-set facilities facility-id
      (merge facility {
        operator: new-operator,
        last-updated: stacks-block-height
      })
    )
    
    (let
      (
        (old-facilities (default-to (list) (map-get? facility-operators current-operator)))
        (new-facilities (default-to (list) (map-get? facility-operators new-operator)))
      )
      (map-set facility-operators current-operator (filter-facility old-facilities facility-id))
      (map-set facility-operators new-operator (unwrap-panic (as-max-len? (append new-facilities facility-id) u50)))
    )
    
    (add-maintenance-record facility-id "Facility ownership transferred")
    (ok true)
  )
)

;; Private Functions

(define-private (add-maintenance-record (facility-id uint) (action (string-ascii 50)))
  (let
    (
      (current-log (default-to (list) (map-get? facility-maintenance-log facility-id)))
      (new-record {
        timestamp: stacks-block-height,
        action: action,
        performed-by: tx-sender
      })
    )
    (map-set facility-maintenance-log facility-id
      (unwrap-panic (as-max-len? (append current-log new-record) u100))
    )
  )
)

(define-private (filter-facility (facilities-list (list 50 uint)) (facility-id uint))
  (filter is-not-target facilities-list)
)

(define-private (is-not-target (id uint))
  true
)

;; title: handwash-facility-registry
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

