;; Transit Bus Accident Investigation Coordinator Smart Contract
;; Document accidents, investigate causes, analyze trends, implement corrective actions, and improve transit safety

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-accident-not-found (err u102))
(define-constant err-investigation-not-found (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-already-closed (err u105))
(define-constant err-not-investigator (err u106))
(define-constant err-invalid-severity (err u107))

;; Investigation status constants
(define-constant status-reported u1)
(define-constant status-assigned u2)
(define-constant status-in-progress u3)
(define-constant status-pending-review u4)
(define-constant status-closed u5)

;; Severity levels
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-major u3)
(define-constant severity-critical u4)

;; Data Variables
(define-data-var accident-nonce uint u0)
(define-data-var investigation-nonce uint u0)
(define-data-var corrective-action-nonce uint u0)

;; Data Maps
(define-map accidents
    uint
    {
        route-number: (string-ascii 20),
        bus-number: (string-ascii 20),
        location: (string-ascii 200),
        date-time: uint,
        reporter: principal,
        severity: uint,
        injuries-count: uint,
        property-damage: bool,
        description: (string-ascii 500),
        is-closed: bool
    }
)

(define-map investigations
    uint
    {
        accident-id: uint,
        investigator: (optional principal),
        assigned-date: uint,
        status: uint,
        findings: (string-ascii 1000),
        root-cause: (string-ascii 500),
        closed-date: uint,
        supervisor-approved: bool
    }
)

(define-map contributing-factors
    { accident-id: uint, factor-index: uint }
    {
        factor-type: (string-ascii 100),
        description: (string-ascii 300),
        recorded-by: principal,
        recorded-date: uint
    }
)

(define-map corrective-actions
    uint
    {
        accident-id: uint,
        action-description: (string-ascii 500),
        proposed-by: principal,
        proposed-date: uint,
        implementation-status: (string-ascii 50),
        implemented-date: uint,
        effectiveness-rating: uint
    }
)

(define-map authorized-investigators
    principal
    {
        name: (string-ascii 100),
        certification: (string-ascii 100),
        is-active: bool,
        authorized-date: uint
    }
)

(define-map accident-factor-count
    uint
    uint
)

;; Authorization Functions
(define-read-only (is-contract-owner)
    (is-eq tx-sender contract-owner)
)

(define-read-only (is-authorized-investigator (user principal))
    (match (map-get? authorized-investigators user)
        investigator-data (get is-active investigator-data)
        false
    )
)

;; Public Functions

;; Authorize investigator
(define-public (authorize-investigator (investigator principal) (name (string-ascii 100)) (certification (string-ascii 100)))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (ok (map-set authorized-investigators investigator {
            name: name,
            certification: certification,
            is-active: true,
            authorized-date: block-height
        }))
    )
)

;; Revoke investigator authorization
(define-public (revoke-investigator (investigator principal))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (match (map-get? authorized-investigators investigator)
            inv-data (ok (map-set authorized-investigators investigator (merge inv-data { is-active: false })))
            err-not-authorized
        )
    )
)

;; Report accident
(define-public (report-accident
    (route-number (string-ascii 20))
    (bus-number (string-ascii 20))
    (location (string-ascii 200))
    (severity uint)
    (injuries-count uint)
    (property-damage bool)
    (description (string-ascii 500)))
    (let
        (
            (accident-id (+ (var-get accident-nonce) u1))
            (investigation-id (+ (var-get investigation-nonce) u1))
        )
        (asserts! (<= severity severity-critical) err-invalid-severity)
        (asserts! (>= severity severity-minor) err-invalid-severity)
        
        ;; Create accident record
        (map-set accidents accident-id {
            route-number: route-number,
            bus-number: bus-number,
            location: location,
            date-time: block-height,
            reporter: tx-sender,
            severity: severity,
            injuries-count: injuries-count,
            property-damage: property-damage,
            description: description,
            is-closed: false
        })
        
        ;; Create investigation record
        (map-set investigations investigation-id {
            accident-id: accident-id,
            investigator: none,
            assigned-date: u0,
            status: status-reported,
            findings: "",
            root-cause: "",
            closed-date: u0,
            supervisor-approved: false
        })
        
        (var-set accident-nonce accident-id)
        (var-set investigation-nonce investigation-id)
        (ok accident-id)
    )
)

;; Assign investigation
(define-public (assign-investigation (investigation-id uint) (investigator principal))
    (let
        (
            (investigation (unwrap! (map-get? investigations investigation-id) err-investigation-not-found))
        )
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (is-authorized-investigator investigator) err-not-authorized)
        (asserts! (is-eq (get status investigation) status-reported) err-invalid-status)
        
        (ok (map-set investigations investigation-id (merge investigation {
            investigator: (some investigator),
            assigned-date: block-height,
            status: status-assigned
        })))
    )
)

;; Update investigation status
(define-public (update-investigation-status (investigation-id uint) (new-status uint) (findings (string-ascii 1000)))
    (let
        (
            (investigation (unwrap! (map-get? investigations investigation-id) err-investigation-not-found))
        )
        (asserts! (is-authorized-investigator tx-sender) err-not-authorized)
        (asserts! (<= new-status status-closed) err-invalid-status)
        (asserts! (not (get supervisor-approved investigation)) err-already-closed)
        
        (ok (map-set investigations investigation-id (merge investigation {
            status: new-status,
            findings: findings
        })))
    )
)

;; Add contributing factor
(define-public (add-contributing-factor 
    (accident-id uint)
    (factor-type (string-ascii 100))
    (description (string-ascii 300)))
    (let
        (
            (accident (unwrap! (map-get? accidents accident-id) err-accident-not-found))
            (current-count (default-to u0 (map-get? accident-factor-count accident-id)))
            (new-index (+ current-count u1))
        )
        (asserts! (is-authorized-investigator tx-sender) err-not-authorized)
        (asserts! (not (get is-closed accident)) err-already-closed)
        
        (map-set contributing-factors { accident-id: accident-id, factor-index: new-index } {
            factor-type: factor-type,
            description: description,
            recorded-by: tx-sender,
            recorded-date: block-height
        })
        
        (map-set accident-factor-count accident-id new-index)
        (ok new-index)
    )
)

;; Propose corrective action
(define-public (propose-corrective-action
    (accident-id uint)
    (action-description (string-ascii 500)))
    (let
        (
            (accident (unwrap! (map-get? accidents accident-id) err-accident-not-found))
            (action-id (+ (var-get corrective-action-nonce) u1))
        )
        (asserts! (is-authorized-investigator tx-sender) err-not-authorized)
        
        (map-set corrective-actions action-id {
            accident-id: accident-id,
            action-description: action-description,
            proposed-by: tx-sender,
            proposed-date: block-height,
            implementation-status: "PROPOSED",
            implemented-date: u0,
            effectiveness-rating: u0
        })
        
        (var-set corrective-action-nonce action-id)
        (ok action-id)
    )
)

;; Implement corrective action
(define-public (implement-corrective-action (action-id uint) (effectiveness-rating uint))
    (let
        (
            (action (unwrap! (map-get? corrective-actions action-id) err-accident-not-found))
        )
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (<= effectiveness-rating u10) err-invalid-status)
        
        (ok (map-set corrective-actions action-id (merge action {
            implementation-status: "IMPLEMENTED",
            implemented-date: block-height,
            effectiveness-rating: effectiveness-rating
        })))
    )
)

;; Close investigation
(define-public (close-investigation (investigation-id uint) (root-cause (string-ascii 500)))
    (let
        (
            (investigation (unwrap! (map-get? investigations investigation-id) err-investigation-not-found))
            (accident (unwrap! (map-get? accidents (get accident-id investigation)) err-accident-not-found))
        )
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (not (get is-closed accident)) err-already-closed)
        
        ;; Update investigation
        (map-set investigations investigation-id (merge investigation {
            status: status-closed,
            root-cause: root-cause,
            closed-date: block-height,
            supervisor-approved: true
        }))
        
        ;; Update accident
        (map-set accidents (get accident-id investigation) (merge accident {
            is-closed: true
        }))
        
        (ok true)
    )
)

;; Read-Only Functions

;; Get accident details
(define-read-only (get-accident-details (accident-id uint))
    (map-get? accidents accident-id)
)

;; Get investigation details
(define-read-only (get-investigation-details (investigation-id uint))
    (map-get? investigations investigation-id)
)

;; Get contributing factor
(define-read-only (get-contributing-factor (accident-id uint) (factor-index uint))
    (map-get? contributing-factors { accident-id: accident-id, factor-index: factor-index })
)

;; Get corrective action
(define-read-only (get-corrective-action (action-id uint))
    (map-get? corrective-actions action-id)
)

;; Get investigator info
(define-read-only (get-investigator-info (investigator principal))
    (map-get? authorized-investigators investigator)
)

;; Get accident factor count
(define-read-only (get-factor-count (accident-id uint))
    (ok (default-to u0 (map-get? accident-factor-count accident-id)))
)

;; Get total accidents
(define-read-only (get-total-accidents)
    (ok (var-get accident-nonce))
)

;; Get total investigations
(define-read-only (get-total-investigations)
    (ok (var-get investigation-nonce))
)

;; Get total corrective actions
(define-read-only (get-total-corrective-actions)
    (ok (var-get corrective-action-nonce))
)

;; Get safety metrics
(define-read-only (get-safety-metrics)
    (ok {
        total-accidents: (var-get accident-nonce),
        total-investigations: (var-get investigation-nonce),
        total-corrective-actions: (var-get corrective-action-nonce)
    })
)

