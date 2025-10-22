;; Public Health Rewards Contract
;; Token incentives for hygiene supply donors, facility hosts, and sanitation volunteers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-unauthorized (err u402))
(define-constant err-invalid-amount (err u403))
(define-constant err-already-claimed (err u404))
(define-constant err-insufficient-balance (err u405))

;; Reward amounts
(define-constant donor-reward-rate u10)
(define-constant facility-host-reward u50)
(define-constant volunteer-reward u25)
(define-constant maintenance-reward u30)
(define-constant quality-check-reward u20)

;; Data Variables
(define-data-var total-rewards-distributed uint u0)
(define-data-var reward-pool uint u1000000)
(define-data-var contribution-counter uint u0)

;; Data Maps
(define-map contributor-balances
  principal
  uint
)

(define-map contributor-stats
  principal
  {
    total-earned: uint,
    donations-count: uint,
    volunteer-hours: uint,
    facilities-hosted: uint,
    last-activity: uint,
    reputation-score: uint
  }
)

(define-map contribution-records
  uint
  {
    contributor: principal,
    contribution-type: (string-ascii 50),
    facility-id: uint,
    reward-amount: uint,
    timestamp: uint,
    verified: bool,
    description: (string-ascii 200)
  }
)

(define-map contributor-contributions
  principal
  (list 200 uint)
)

(define-map reward-multipliers
  principal
  uint
)

(define-map verified-volunteers
  principal
  bool
)

(define-map facility-hosts
  uint
  principal
)

;; Read-Only Functions

(define-read-only (get-balance (contributor principal))
  (ok (default-to u0 (map-get? contributor-balances contributor)))
)

(define-read-only (get-contributor-stats (contributor principal))
  (ok (map-get? contributor-stats contributor))
)

(define-read-only (get-contribution-record (record-id uint))
  (ok (map-get? contribution-records record-id))
)

(define-read-only (get-contributor-history (contributor principal))
  (ok (default-to (list) (map-get? contributor-contributions contributor)))
)

(define-read-only (get-total-rewards-distributed)
  (ok (var-get total-rewards-distributed))
)

(define-read-only (get-reward-pool)
  (ok (var-get reward-pool))
)

(define-read-only (get-reward-multiplier (contributor principal))
  (ok (default-to u100 (map-get? reward-multipliers contributor)))
)

(define-read-only (is-verified-volunteer (volunteer principal))
  (ok (default-to false (map-get? verified-volunteers volunteer)))
)

(define-read-only (get-facility-host (facility-id uint))
  (ok (map-get? facility-hosts facility-id))
)

(define-read-only (calculate-reward (base-amount uint) (contributor principal))
  (let
    (
      (multiplier (default-to u100 (map-get? reward-multipliers contributor)))
    )
    (ok (/ (* base-amount multiplier) u100))
  )
)

;; Public Functions

(define-public (register-facility-host (facility-id uint) (host principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set facility-hosts facility-id host)
    (ok true)
  )
)

(define-public (verify-volunteer (volunteer principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set verified-volunteers volunteer true)
    (ok true)
  )
)

(define-public (set-reward-multiplier (contributor principal) (multiplier uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= multiplier u50) (<= multiplier u200)) err-invalid-amount)
    (map-set reward-multipliers contributor multiplier)
    (ok true)
  )
)

(define-public (record-donation-contribution
  (donor principal)
  (facility-id uint)
  (donation-value uint)
  (description (string-ascii 200))
)
  (let
    (
      (reward-amount (/ (* donation-value donor-reward-rate) u100))
      (multiplier (default-to u100 (map-get? reward-multipliers donor)))
      (final-reward (/ (* reward-amount multiplier) u100))
      (new-record-id (+ (var-get contribution-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= final-reward (var-get reward-pool)) err-insufficient-balance)
    
    (map-set contribution-records new-record-id {
      contributor: donor,
      contribution-type: "donation",
      facility-id: facility-id,
      reward-amount: final-reward,
      timestamp: stacks-block-height,
      verified: true,
      description: description
    })
    
    (let
      (
        (contrib-list (default-to (list) (map-get? contributor-contributions donor)))
      )
      (map-set contributor-contributions donor
        (unwrap-panic (as-max-len? (append contrib-list new-record-id) u200))
      )
    )
    
    (unwrap-panic (award-tokens donor final-reward))
    (unwrap-panic (update-contributor-stats donor "donation"))
    
    (var-set contribution-counter new-record-id)
    (ok new-record-id)
  )
)

(define-public (record-volunteer-contribution
  (volunteer principal)
  (facility-id uint)
  (hours uint)
  (description (string-ascii 200))
)
  (let
    (
      (reward-amount (* hours volunteer-reward))
      (multiplier (default-to u100 (map-get? reward-multipliers volunteer)))
      (final-reward (/ (* reward-amount multiplier) u100))
      (new-record-id (+ (var-get contribution-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (default-to false (map-get? verified-volunteers volunteer)) err-unauthorized)
    (asserts! (<= final-reward (var-get reward-pool)) err-insufficient-balance)
    
    (map-set contribution-records new-record-id {
      contributor: volunteer,
      contribution-type: "volunteer",
      facility-id: facility-id,
      reward-amount: final-reward,
      timestamp: stacks-block-height,
      verified: true,
      description: description
    })
    
    (let
      (
        (contrib-list (default-to (list) (map-get? contributor-contributions volunteer)))
      )
      (map-set contributor-contributions volunteer
        (unwrap-panic (as-max-len? (append contrib-list new-record-id) u200))
      )
    )
    
    (unwrap-panic (award-tokens volunteer final-reward))
    (unwrap-panic (update-volunteer-stats volunteer hours))
    
    (var-set contribution-counter new-record-id)
    (ok new-record-id)
  )
)

(define-public (record-maintenance-contribution
  (maintainer principal)
  (facility-id uint)
  (description (string-ascii 200))
)
  (let
    (
      (reward-amount maintenance-reward)
      (multiplier (default-to u100 (map-get? reward-multipliers maintainer)))
      (final-reward (/ (* reward-amount multiplier) u100))
      (new-record-id (+ (var-get contribution-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= final-reward (var-get reward-pool)) err-insufficient-balance)
    
    (map-set contribution-records new-record-id {
      contributor: maintainer,
      contribution-type: "maintenance",
      facility-id: facility-id,
      reward-amount: final-reward,
      timestamp: stacks-block-height,
      verified: true,
      description: description
    })
    
    (let
      (
        (contrib-list (default-to (list) (map-get? contributor-contributions maintainer)))
      )
      (map-set contributor-contributions maintainer
        (unwrap-panic (as-max-len? (append contrib-list new-record-id) u200))
      )
    )
    
    (unwrap-panic (award-tokens maintainer final-reward))
    (unwrap-panic (update-contributor-stats maintainer "maintenance"))
    
    (var-set contribution-counter new-record-id)
    (ok new-record-id)
  )
)

(define-public (record-quality-check-contribution
  (inspector principal)
  (facility-id uint)
  (description (string-ascii 200))
)
  (let
    (
      (reward-amount quality-check-reward)
      (multiplier (default-to u100 (map-get? reward-multipliers inspector)))
      (final-reward (/ (* reward-amount multiplier) u100))
      (new-record-id (+ (var-get contribution-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= final-reward (var-get reward-pool)) err-insufficient-balance)
    
    (map-set contribution-records new-record-id {
      contributor: inspector,
      contribution-type: "quality-check",
      facility-id: facility-id,
      reward-amount: final-reward,
      timestamp: stacks-block-height,
      verified: true,
      description: description
    })
    
    (let
      (
        (contrib-list (default-to (list) (map-get? contributor-contributions inspector)))
      )
      (map-set contributor-contributions inspector
        (unwrap-panic (as-max-len? (append contrib-list new-record-id) u200))
      )
    )
    
    (unwrap-panic (award-tokens inspector final-reward))
    (unwrap-panic (update-contributor-stats inspector "quality-check"))
    
    (var-set contribution-counter new-record-id)
    (ok new-record-id)
  )
)

(define-public (claim-facility-host-reward (facility-id uint))
  (let
    (
      (host (unwrap! (map-get? facility-hosts facility-id) err-not-found))
      (reward-amount facility-host-reward)
    )
    (asserts! (is-eq tx-sender host) err-unauthorized)
    (asserts! (<= reward-amount (var-get reward-pool)) err-insufficient-balance)
    
    (unwrap-panic (award-tokens host reward-amount))
    (unwrap-panic (update-host-stats host))
    (ok reward-amount)
  )
)

(define-public (replenish-reward-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set reward-pool (+ (var-get reward-pool) amount))
    (ok true)
  )
)

;; Private Functions

(define-private (award-tokens (recipient principal) (amount uint))
  (let
    (
      (current-balance (default-to u0 (map-get? contributor-balances recipient)))
      (new-balance (+ current-balance amount))
    )
    (map-set contributor-balances recipient new-balance)
    (var-set reward-pool (- (var-get reward-pool) amount))
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) amount))
    (ok true)
  )
)

(define-private (update-contributor-stats (contributor principal) (contrib-type (string-ascii 50)))
  (let
    (
      (current-stats (default-to
        {
          total-earned: u0,
          donations-count: u0,
          volunteer-hours: u0,
          facilities-hosted: u0,
          last-activity: u0,
          reputation-score: u0
        }
        (map-get? contributor-stats contributor)
      ))
    )
    (map-set contributor-stats contributor
      (merge current-stats {
        donations-count: (if (is-eq contrib-type "donation")
          (+ (get donations-count current-stats) u1)
          (get donations-count current-stats)
        ),
        last-activity: stacks-block-height,
        reputation-score: (+ (get reputation-score current-stats) u1)
      })
    )
    (ok true)
  )
)

(define-private (update-volunteer-stats (volunteer principal) (hours uint))
  (let
    (
      (current-stats (default-to
        {
          total-earned: u0,
          donations-count: u0,
          volunteer-hours: u0,
          facilities-hosted: u0,
          last-activity: u0,
          reputation-score: u0
        }
        (map-get? contributor-stats volunteer)
      ))
    )
    (map-set contributor-stats volunteer
      (merge current-stats {
        volunteer-hours: (+ (get volunteer-hours current-stats) hours),
        last-activity: stacks-block-height,
        reputation-score: (+ (get reputation-score current-stats) u2)
      })
    )
    (ok true)
  )
)

(define-private (update-host-stats (host principal))
  (let
    (
      (current-stats (default-to
        {
          total-earned: u0,
          donations-count: u0,
          volunteer-hours: u0,
          facilities-hosted: u0,
          last-activity: u0,
          reputation-score: u0
        }
        (map-get? contributor-stats host)
      ))
    )
    (map-set contributor-stats host
      (merge current-stats {
        facilities-hosted: (+ (get facilities-hosted current-stats) u1),
        last-activity: stacks-block-height,
        reputation-score: (+ (get reputation-score current-stats) u5)
      })
    )
    (ok true)
  )
)

;; title: public-health-rewards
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

