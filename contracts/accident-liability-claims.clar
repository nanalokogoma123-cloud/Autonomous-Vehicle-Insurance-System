;; Accident Liability Claims Contract
;; Automated claim processing for accidents and liability based on vehicle telemetry and fault determination

;; Error constants
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-invalid-claim (err u202))
(define-constant err-invalid-data (err u203))
(define-constant err-claim-exists (err u204))
(define-constant err-claim-not-found (err u205))
(define-constant err-claim-already-processed (err u206))
(define-constant err-contract-paused (err u207))
(define-constant err-insufficient-funds (err u208))
(define-constant err-invalid-amount (err u209))
(define-constant err-invalid-policy (err u210))
(define-constant err-policy-expired (err u211))
(define-constant err-invalid-timestamp (err u212))
(define-constant err-fraud-detected (err u213))
(define-constant err-claim-expired (err u214))

;; Contract constants
(define-constant max-claim-amount u100000000) ;; 100 STX max claim
(define-constant claim-expiry-period u144000) ;; ~1000 blocks (about 1 week)
(define-constant fraud-threshold-score u900) ;; Fraud detection threshold
(define-constant min-liability-coverage u1000000) ;; 1 STX minimum

;; Contract owner and state
(define-data-var contract-owner principal tx-sender)
(define-data-var contract-paused bool false)
(define-data-var claim-processing-fee uint u5000) ;; Fee in micro-STX
(define-data-var total-claims-paid uint u0)
(define-data-var total-claims-processed uint u0)
(define-data-var contract-balance uint u0)

;; Policy data structure
(define-map insurance-policies principal {
    policy-holder: principal,
    policy-id: (string-ascii 64),
    coverage-amount: uint,
    premium-paid: uint,
    policy-start: uint,
    policy-end: uint,
    active: bool,
    liability-coverage: uint,
    comprehensive-coverage: uint,
    deductible: uint,
    risk-level: uint
})

;; Claim data structure
(define-map claims (tuple (policy-holder principal) (claim-id uint)) {
    claim-id: uint,
    policy-holder: principal,
    incident-timestamp: uint,
    claim-timestamp: uint,
    incident-type: (string-ascii 32),
    damage-amount: uint,
    liability-amount: uint,
    location-lat: int,
    location-lng: int,
    vehicles-involved: uint,
    fault-determination: uint, ;; 0-100 percentage fault
    severity-score: uint,
    weather-conditions: uint,
    road-conditions: uint,
    traffic-density: uint,
    status: (string-ascii 16), ;; pending, approved, rejected, paid
    payout-amount: uint,
    processing-timestamp: uint,
    investigator: (optional principal),
    fraud-score: uint
})

;; Incident data for multi-vehicle accidents
(define-map incident-data (tuple (incident-id uint) (vehicle principal)) {
    vehicle-owner: principal,
    speed-at-impact: uint,
    braking-distance: uint,
    impact-force: uint,
    airbag-deployed: bool,
    seatbelt-usage: bool,
    driver-attention: uint,
    vehicle-maintenance: uint,
    safety-features: uint,
    fault-percentage: uint
})

;; Liability determinations
(define-map liability-assessments uint {
    incident-id: uint,
    primary-fault-vehicle: principal,
    fault-distribution: (list 10 {vehicle: principal, percentage: uint}),
    contributing-factors: (string-ascii 256),
    assessment-confidence: uint,
    manual-review-required: bool,
    assessment-timestamp: uint,
    assessor: principal
})

;; Fraud detection data
(define-map fraud-indicators (tuple (policy-holder principal) (incident-timestamp uint)) {
    suspicious-patterns: uint,
    claim-frequency: uint,
    damage-consistency: uint,
    witness-availability: uint,
    documentation-quality: uint,
    behavioral-indicators: uint,
    total-fraud-score: uint,
    investigation-required: bool
})

;; Payout history
(define-map payout-history (tuple (policy-holder principal) (payout-id uint)) {
    claim-id: uint,
    payout-amount: uint,
    payout-timestamp: uint,
    payout-reason: (string-ascii 128),
    transaction-id: (optional (buff 32))
})

;; Counters and trackers
(define-data-var next-claim-id uint u1)
(define-data-var next-incident-id uint u1)
(define-data-var next-payout-id uint u1)
(define-data-var total-policies uint u0)

;; Read-only functions
(define-read-only (get-policy-info (policy-holder principal))
    (map-get? insurance-policies policy-holder)
)

(define-read-only (get-claim-info (policy-holder principal) (claim-id uint))
    (map-get? claims (tuple (policy-holder policy-holder) (claim-id claim-id)))
)

(define-read-only (get-incident-data (incident-id uint) (vehicle principal))
    (map-get? incident-data (tuple (incident-id incident-id) (vehicle vehicle)))
)

(define-read-only (get-liability-assessment (incident-id uint))
    (map-get? liability-assessments incident-id)
)

(define-read-only (get-fraud-indicators (policy-holder principal) (incident-timestamp uint))
    (map-get? fraud-indicators (tuple (policy-holder policy-holder) (incident-timestamp incident-timestamp)))
)

(define-read-only (get-payout-history (policy-holder principal) (payout-id uint))
    (map-get? payout-history (tuple (policy-holder policy-holder) (payout-id payout-id)))
)

(define-read-only (get-contract-owner)
    (var-get contract-owner)
)

(define-read-only (is-contract-paused)
    (var-get contract-paused)
)

(define-read-only (get-processing-fee)
    (var-get claim-processing-fee)
)

(define-read-only (get-contract-stats)
    (ok {
        total-claims-paid: (var-get total-claims-paid),
        total-claims-processed: (var-get total-claims-processed),
        contract-balance: (var-get contract-balance),
        total-policies: (var-get total-policies)
    })
)

(define-read-only (calculate-liability-amount (damage-amount uint) (fault-percentage uint))
    (ok (/ (* damage-amount fault-percentage) u100))
)

;; Administrative functions
(define-public (set-contract-owner (new-owner principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (var-set contract-owner new-owner)
        (ok true)
    )
)

(define-public (pause-contract (pause bool))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (var-set contract-paused pause)
        (ok pause)
    )
)

(define-public (set-processing-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (asserts! (<= new-fee u50000) err-invalid-amount) ;; Max 0.05 STX
        (var-set claim-processing-fee new-fee)
        (ok new-fee)
    )
)

(define-public (add-contract-funds)
    (let (
        (amount (stx-get-balance tx-sender))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (asserts! (> amount u0) err-invalid-amount)
        
        ;; Transfer funds to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set contract-balance (+ (var-get contract-balance) amount))
        (ok amount)
    )
)

;; Policy management
(define-public (create-policy
    (policy-id (string-ascii 64))
    (coverage-amount uint)
    (premium-amount uint)
    (policy-duration uint)
    (liability-coverage uint)
    (comprehensive-coverage uint)
    (deductible uint)
    (risk-level uint)
)
    (begin
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-none (get-policy-info tx-sender)) err-invalid-policy)
        (asserts! (>= coverage-amount min-liability-coverage) err-invalid-amount)
        (asserts! (> policy-duration u0) err-invalid-data)
        (asserts! (<= risk-level u1000) err-invalid-data)
        
        (map-set insurance-policies tx-sender {
            policy-holder: tx-sender,
            policy-id: policy-id,
            coverage-amount: coverage-amount,
            premium-paid: premium-amount,
            policy-start: burn-block-height,
            policy-end: (+ burn-block-height policy-duration),
            active: true,
            liability-coverage: liability-coverage,
            comprehensive-coverage: comprehensive-coverage,
            deductible: deductible,
            risk-level: risk-level
        })
        
        (var-set total-policies (+ (var-get total-policies) u1))
        (ok true)
    )
)

(define-public (renew-policy (new-premium uint) (duration uint))
    (let (
        (policy-info (unwrap! (get-policy-info tx-sender) err-invalid-policy))
    )
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (get active policy-info) err-invalid-policy)
        (asserts! (> duration u0) err-invalid-data)
        
        (map-set insurance-policies tx-sender 
            (merge policy-info {
                premium-paid: (+ (get premium-paid policy-info) new-premium),
                policy-end: (+ burn-block-height duration)
            })
        )
        (ok true)
    )
)

;; Claim filing and processing
(define-public (file-claim
    (incident-timestamp uint)
    (incident-type (string-ascii 32))
    (damage-amount uint)
    (liability-amount uint)
    (location-lat int)
    (location-lng int)
    (vehicles-involved uint)
    (severity-score uint)
    (weather-conditions uint)
    (road-conditions uint)
    (traffic-density uint)
)
    (let (
        (policy-info (unwrap! (get-policy-info tx-sender) err-invalid-policy))
        (claim-id (var-get next-claim-id))
        (current-time burn-block-height)
    )
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (get active policy-info) err-invalid-policy)
        (asserts! (< current-time (get policy-end policy-info)) err-policy-expired)
        (asserts! (<= damage-amount max-claim-amount) err-invalid-amount)
        (asserts! (> incident-timestamp u0) err-invalid-timestamp)
        (asserts! (>= vehicles-involved u1) err-invalid-data)
        
        ;; Create claim record
        (map-set claims (tuple (policy-holder tx-sender) (claim-id claim-id)) {
            claim-id: claim-id,
            policy-holder: tx-sender,
            incident-timestamp: incident-timestamp,
            claim-timestamp: current-time,
            incident-type: incident-type,
            damage-amount: damage-amount,
            liability-amount: liability-amount,
            location-lat: location-lat,
            location-lng: location-lng,
            vehicles-involved: vehicles-involved,
            fault-determination: u0, ;; To be determined
            severity-score: severity-score,
            weather-conditions: weather-conditions,
            road-conditions: road-conditions,
            traffic-density: traffic-density,
            status: "pending",
            payout-amount: u0,
            processing-timestamp: u0,
            investigator: none,
            fraud-score: u0
        })
        
        ;; Perform initial fraud check
        (let (
            (fraud-score (calculate-fraud-score tx-sender incident-timestamp damage-amount))
        )
            (map-set fraud-indicators (tuple (policy-holder tx-sender) (incident-timestamp incident-timestamp)) {
                suspicious-patterns: u0,
                claim-frequency: (get-claim-frequency tx-sender),
                damage-consistency: (validate-damage-consistency damage-amount severity-score),
                witness-availability: u50, ;; Default score
                documentation-quality: u50, ;; Default score
                behavioral-indicators: u0,
                total-fraud-score: fraud-score,
                investigation-required: (> fraud-score fraud-threshold-score)
            })
            
            (var-set next-claim-id (+ claim-id u1))
            (ok claim-id)
        )
    )
)

(define-public (process-claim
    (policy-holder principal)
    (claim-id uint)
    (fault-percentage uint)
    (approved bool)
    (payout-amount uint)
)
    (let (
        (claim-info (unwrap! (get-claim-info policy-holder claim-id) err-claim-not-found))
        (policy-info (unwrap! (get-policy-info policy-holder) err-invalid-policy))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-eq (get status claim-info) "pending") err-claim-already-processed)
        (asserts! (<= fault-percentage u100) err-invalid-data)
        
        (if approved
            (begin
                (asserts! (>= (var-get contract-balance) payout-amount) err-insufficient-funds)
                (asserts! (<= payout-amount (get coverage-amount policy-info)) err-invalid-amount)
                
                ;; Update claim status to approved and paid
                (map-set claims (tuple (policy-holder policy-holder) (claim-id claim-id)) 
                    (merge claim-info {
                        fault-determination: fault-percentage,
                        status: "paid",
                        payout-amount: payout-amount,
                        processing-timestamp: burn-block-height,
                        investigator: (some tx-sender)
                    })
                )
                
                ;; Process payout
                (try! (as-contract (stx-transfer? payout-amount tx-sender policy-holder)))
                
                ;; Update contract state
                (var-set contract-balance (- (var-get contract-balance) payout-amount))
                (var-set total-claims-paid (+ (var-get total-claims-paid) payout-amount))
                (var-set total-claims-processed (+ (var-get total-claims-processed) u1))
                
                ;; Record payout
                (let (
                    (payout-id (var-get next-payout-id))
                )
                    (map-set payout-history (tuple (policy-holder policy-holder) (payout-id payout-id)) {
                        claim-id: claim-id,
                        payout-amount: payout-amount,
                        payout-timestamp: burn-block-height,
                        payout-reason: "claim-approved",
                        transaction-id: none
                    })
                    (var-set next-payout-id (+ payout-id u1))
                )
                
                (ok payout-amount)
            )
            (begin
                ;; Reject claim
                (map-set claims (tuple (policy-holder policy-holder) (claim-id claim-id)) 
                    (merge claim-info {
                        fault-determination: fault-percentage,
                        status: "rejected",
                        payout-amount: u0,
                        processing-timestamp: burn-block-height,
                        investigator: (some tx-sender)
                    })
                )
                (var-set total-claims-processed (+ (var-get total-claims-processed) u1))
                (ok u0)
            )
        )
    )
)

;; Incident and liability assessment
(define-public (record-incident-data
    (incident-id uint)
    (vehicle-owner principal)
    (speed-at-impact uint)
    (braking-distance uint)
    (impact-force uint)
    (airbag-deployed bool)
    (seatbelt-usage bool)
    (driver-attention uint)
    (vehicle-maintenance uint)
    (safety-features uint)
)
    (begin
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (asserts! (<= speed-at-impact u300) err-invalid-data)
        (asserts! (<= driver-attention u100) err-invalid-data)
        
        (let (
            (fault-percentage (calculate-fault-percentage speed-at-impact braking-distance impact-force driver-attention))
        )
            (map-set incident-data (tuple (incident-id incident-id) (vehicle vehicle-owner)) {
                vehicle-owner: vehicle-owner,
                speed-at-impact: speed-at-impact,
                braking-distance: braking-distance,
                impact-force: impact-force,
                airbag-deployed: airbag-deployed,
                seatbelt-usage: seatbelt-usage,
                driver-attention: driver-attention,
                vehicle-maintenance: vehicle-maintenance,
                safety-features: safety-features,
                fault-percentage: fault-percentage
            })
            
            (ok fault-percentage)
        )
    )
)

(define-public (assess-liability
    (incident-id uint)
    (primary-fault-vehicle principal)
    (fault-distribution (list 10 {vehicle: principal, percentage: uint}))
    (contributing-factors (string-ascii 256))
    (assessment-confidence uint)
    (manual-review-required bool)
)
    (begin
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (asserts! (<= assessment-confidence u100) err-invalid-data)
        
        (map-set liability-assessments incident-id {
            incident-id: incident-id,
            primary-fault-vehicle: primary-fault-vehicle,
            fault-distribution: fault-distribution,
            contributing-factors: contributing-factors,
            assessment-confidence: assessment-confidence,
            manual-review-required: manual-review-required,
            assessment-timestamp: burn-block-height,
            assessor: tx-sender
        })
        
        (ok true)
    )
)

;; Helper functions for fraud detection and calculations
(define-private (calculate-fraud-score (policy-holder principal) (incident-timestamp uint) (damage-amount uint))
    (let (
        (claim-frequency (get-claim-frequency policy-holder))
        (damage-score (if (> damage-amount u50000000) u200 u50)) ;; High damage suspicious
        (timing-score (if (< (- burn-block-height incident-timestamp) u144) u100 u0)) ;; Very recent claim
    )
        (+ (+ claim-frequency damage-score) timing-score)
    )
)

(define-private (get-claim-frequency (policy-holder principal))
    u50 ;; Simplified - in real implementation, count recent claims
)

(define-private (validate-damage-consistency (damage-amount uint) (severity-score uint))
    (if (and (> damage-amount u10000000) (< severity-score u30))
        u200 ;; High damage, low severity - suspicious
        u50  ;; Normal consistency
    )
)

(define-private (calculate-fault-percentage (speed uint) (braking-distance uint) (impact-force uint) (attention uint))
    (let (
        (speed-factor (if (> speed u80) u30 u10))
        (braking-factor (if (< braking-distance u10) u25 u5))
        (impact-factor (if (> impact-force u1000) u20 u10))
        (attention-factor (if (< attention u50) u25 u5))
    )
        (let (
            (total-fault (+ (+ (+ speed-factor braking-factor) impact-factor) attention-factor))
        )
            (if (> total-fault u100) u100 total-fault)
        )
    )
)

;; title: accident-liability-claims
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

