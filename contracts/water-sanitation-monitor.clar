;; Water Sanitation Monitor Contract
;; Monitor water quality, temperature, and coordinate plumbing maintenance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-reading (err u203))
(define-constant err-alert-exists (err u204))

;; Quality thresholds
(define-constant min-safe-quality u70)
(define-constant max-safe-temp u45)
(define-constant min-safe-temp u5)

;; Data Variables
(define-data-var reading-counter uint u0)
(define-data-var alert-counter uint u0)
(define-data-var maintenance-counter uint u0)

;; Data Maps
(define-map water-quality-readings
  uint
  {
    facility-id: uint,
    quality-score: uint,
    temperature: int,
    ph-level: uint,
    turbidity: uint,
    chlorine-level: uint,
    tested-by: principal,
    timestamp: uint,
    passed: bool
  }
)

(define-map facility-readings
  uint
  (list 200 uint)
)

(define-map quality-alerts
  uint
  {
    facility-id: uint,
    alert-type: (string-ascii 50),
    severity: (string-ascii 20),
    description: (string-ascii 200),
    created-at: uint,
    resolved: bool,
    resolved-at: (optional uint),
    resolved-by: (optional principal)
  }
)

(define-map facility-alerts
  uint
  (list 100 uint)
)

(define-map maintenance-requests
  uint
  {
    facility-id: uint,
    request-type: (string-ascii 50),
    description: (string-ascii 200),
    priority: (string-ascii 20),
    requested-by: principal,
    requested-at: uint,
    assigned-to: (optional principal),
    completed: bool,
    completed-at: (optional uint)
  }
)

(define-map facility-maintenance
  uint
  (list 100 uint)
)

(define-map authorized-testers
  principal
  bool
)

;; Read-Only Functions

(define-read-only (get-reading (reading-id uint))
  (ok (map-get? water-quality-readings reading-id))
)

(define-read-only (get-facility-readings (facility-id uint))
  (ok (default-to (list) (map-get? facility-readings facility-id)))
)

(define-read-only (get-latest-reading (facility-id uint))
  (let
    (
      (readings (default-to (list) (map-get? facility-readings facility-id)))
    )
    (if (> (len readings) u0)
      (ok (map-get? water-quality-readings (unwrap-panic (element-at? readings (- (len readings) u1)))))
      (err err-not-found)
    )
  )
)

(define-read-only (get-alert (alert-id uint))
  (ok (map-get? quality-alerts alert-id))
)

(define-read-only (get-facility-alerts (facility-id uint))
  (ok (default-to (list) (map-get? facility-alerts facility-id)))
)

(define-read-only (get-active-alerts (facility-id uint))
  (ok (filter-active-alerts (default-to (list) (map-get? facility-alerts facility-id))))
)

(define-read-only (get-maintenance-request (request-id uint))
  (ok (map-get? maintenance-requests request-id))
)

(define-read-only (get-facility-maintenance (facility-id uint))
  (ok (default-to (list) (map-get? facility-maintenance facility-id)))
)

(define-read-only (is-authorized-tester (tester principal))
  (ok (default-to false (map-get? authorized-testers tester)))
)

(define-read-only (get-reading-count)
  (ok (var-get reading-counter))
)

;; Public Functions

(define-public (authorize-tester (tester principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-testers tester true)
    (ok true)
  )
)

(define-public (revoke-tester (tester principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-testers tester false)
    (ok true)
  )
)

(define-public (record-water-quality
  (facility-id uint)
  (quality-score uint)
  (temperature int)
  (ph-level uint)
  (turbidity uint)
  (chlorine-level uint)
)
  (let
    (
      (new-reading-id (+ (var-get reading-counter) u1))
      (passed (and 
        (>= quality-score min-safe-quality)
        (and (>= temperature (to-int min-safe-temp)) (<= temperature (to-int max-safe-temp)))
      ))
    )
    (asserts! (default-to false (map-get? authorized-testers tx-sender)) err-unauthorized)
    (asserts! (<= quality-score u100) err-invalid-reading)
    (asserts! (<= ph-level u140) err-invalid-reading)
    
    (map-set water-quality-readings new-reading-id {
      facility-id: facility-id,
      quality-score: quality-score,
      temperature: temperature,
      ph-level: ph-level,
      turbidity: turbidity,
      chlorine-level: chlorine-level,
      tested-by: tx-sender,
      timestamp: stacks-block-height,
      passed: passed
    })
    
    (let
      (
        (facility-reading-list (default-to (list) (map-get? facility-readings facility-id)))
      )
      (map-set facility-readings facility-id
        (unwrap-panic (as-max-len? (append facility-reading-list new-reading-id) u200))
      )
    )
    
    (var-set reading-counter new-reading-id)
    
    (if (not passed)
      (begin
        (unwrap-panic (create-quality-alert facility-id "Water Quality Failure" "high" "Water quality below safe threshold"))
        (ok new-reading-id)
      )
      (ok new-reading-id)
    )
  )
)

(define-public (create-quality-alert
  (facility-id uint)
  (alert-type (string-ascii 50))
  (severity (string-ascii 20))
  (description (string-ascii 200))
)
  (let
    (
      (new-alert-id (+ (var-get alert-counter) u1))
    )
    (map-set quality-alerts new-alert-id {
      facility-id: facility-id,
      alert-type: alert-type,
      severity: severity,
      description: description,
      created-at: stacks-block-height,
      resolved: false,
      resolved-at: none,
      resolved-by: none
    })
    
    (let
      (
        (facility-alert-list (default-to (list) (map-get? facility-alerts facility-id)))
      )
      (map-set facility-alerts facility-id
        (unwrap-panic (as-max-len? (append facility-alert-list new-alert-id) u100))
      )
    )
    
    (var-set alert-counter new-alert-id)
    (ok new-alert-id)
  )
)

(define-public (resolve-alert (alert-id uint))
  (let
    (
      (alert (unwrap! (map-get? quality-alerts alert-id) err-not-found))
    )
    (asserts! (default-to false (map-get? authorized-testers tx-sender)) err-unauthorized)
    (asserts! (not (get resolved alert)) err-invalid-reading)
    
    (map-set quality-alerts alert-id
      (merge alert {
        resolved: true,
        resolved-at: (some stacks-block-height),
        resolved-by: (some tx-sender)
      })
    )
    (ok true)
  )
)

(define-public (request-maintenance
  (facility-id uint)
  (request-type (string-ascii 50))
  (description (string-ascii 200))
  (priority (string-ascii 20))
)
  (let
    (
      (new-request-id (+ (var-get maintenance-counter) u1))
    )
    (map-set maintenance-requests new-request-id {
      facility-id: facility-id,
      request-type: request-type,
      description: description,
      priority: priority,
      requested-by: tx-sender,
      requested-at: stacks-block-height,
      assigned-to: none,
      completed: false,
      completed-at: none
    })
    
    (let
      (
        (facility-maint-list (default-to (list) (map-get? facility-maintenance facility-id)))
      )
      (map-set facility-maintenance facility-id
        (unwrap-panic (as-max-len? (append facility-maint-list new-request-id) u100))
      )
    )
    
    (var-set maintenance-counter new-request-id)
    (ok new-request-id)
  )
)

(define-public (assign-maintenance (request-id uint) (technician principal))
  (let
    (
      (request (unwrap! (map-get? maintenance-requests request-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get completed request)) err-invalid-reading)
    
    (map-set maintenance-requests request-id
      (merge request {
        assigned-to: (some technician)
      })
    )
    (ok true)
  )
)

(define-public (complete-maintenance (request-id uint))
  (let
    (
      (request (unwrap! (map-get? maintenance-requests request-id) err-not-found))
    )
    (asserts! 
      (or 
        (is-eq tx-sender contract-owner)
        (is-eq (some tx-sender) (get assigned-to request))
      )
      err-unauthorized
    )
    (asserts! (not (get completed request)) err-invalid-reading)
    
    (map-set maintenance-requests request-id
      (merge request {
        completed: true,
        completed-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

;; Private Functions

(define-private (filter-active-alerts (alert-ids (list 100 uint)))
  (filter is-alert-active alert-ids)
)

(define-private (is-alert-active (alert-id uint))
  (match (map-get? quality-alerts alert-id)
    alert (not (get resolved alert))
    false
  )
)

;; title: water-sanitation-monitor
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

