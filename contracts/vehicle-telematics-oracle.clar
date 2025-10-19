;; Vehicle Telematics Oracle Contract
;; Manages real-time vehicle sensor data and traffic conditions for driving risk assessment

;; Error constants
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-invalid-vehicle (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-vehicle-exists (err u104))
(define-constant err-vehicle-not-found (err u105))
(define-constant err-invalid-risk-score (err u106))
(define-constant err-contract-paused (err u107))
(define-constant err-invalid-timestamp (err u108))
(define-constant err-insufficient-balance (err u109))
(define-constant err-invalid-premium (err u110))

;; Contract owner
(define-data-var contract-owner principal tx-sender)
(define-data-var contract-paused bool false)
(define-data-var oracle-fee uint u1000) ;; Fee in micro-STX
(define-data-var risk-threshold uint u750) ;; Risk threshold out of 1000

;; Vehicle data structure
(define-map vehicles principal {
    owner: principal,
    vehicle-id: (string-ascii 64),
    make-model: (string-ascii 128),
    year: uint,
    registration-date: uint,
    active: bool,
    total-distance: uint,
    total-trips: uint,
    current-risk-score: uint,
    last-update: uint,
    premium-rate: uint,
    policy-active: bool
})

;; Telematics data structure
(define-map telematics-data (tuple (vehicle principal) (timestamp uint)) {
    speed: uint,
    location-lat: int,
    location-lng: int,
    acceleration: int,
    braking-force: int,
    harsh-turns: uint,
    traffic-density: uint,
    weather-condition: uint,
    road-type: uint,
    time-of-day: uint
})

;; Risk assessment data
(define-map risk-assessments (tuple (vehicle principal) (period uint)) {
    base-score: uint,
    speed-score: uint,
    behavior-score: uint,
    environment-score: uint,
    final-score: uint,
    distance-driven: uint,
    incidents: uint,
    assessment-timestamp: uint
})

;; Trip data for detailed tracking
(define-map trip-data (tuple (vehicle principal) (trip-id uint)) {
    start-time: uint,
    end-time: uint,
    distance: uint,
    avg-speed: uint,
    max-speed: uint,
    harsh-events: uint,
    risk-score: uint,
    fuel-efficiency: uint
})

;; Traffic condition data
(define-map traffic-conditions uint {
    density-level: uint,
    congestion-factor: uint,
    accident-reports: uint,
    weather-impact: uint,
    visibility: uint,
    road-conditions: uint,
    timestamp: uint
})

;; Vehicle counters
(define-data-var next-trip-id uint u1)
(define-data-var total-vehicles uint u0)
(define-data-var total-assessments uint u0)

;; Read-only functions
(define-read-only (get-vehicle-info (vehicle principal))
    (map-get? vehicles vehicle)
)

(define-read-only (get-telematics-data (vehicle principal) (timestamp uint))
    (map-get? telematics-data (tuple (vehicle vehicle) (timestamp timestamp)))
)

(define-read-only (get-risk-assessment (vehicle principal) (period uint))
    (map-get? risk-assessments (tuple (vehicle vehicle) (period period)))
)

(define-read-only (get-trip-data (vehicle principal) (trip-id uint))
    (map-get? trip-data (tuple (vehicle vehicle) (trip-id trip-id)))
)

(define-read-only (get-traffic-conditions (area-id uint))
    (map-get? traffic-conditions area-id)
)

(define-read-only (get-contract-owner)
    (var-get contract-owner)
)

(define-read-only (is-contract-paused)
    (var-get contract-paused)
)

(define-read-only (get-oracle-fee)
    (var-get oracle-fee)
)

(define-read-only (get-risk-threshold)
    (var-get risk-threshold)
)

(define-read-only (calculate-premium-rate (vehicle principal))
    (let (
        (vehicle-info (unwrap! (get-vehicle-info vehicle) (err err-vehicle-not-found)))
        (risk-score (get current-risk-score vehicle-info))
        (base-premium u5000) ;; Base premium in micro-STX
    )
        (ok (+ base-premium (* risk-score u10)))
    )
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

(define-public (set-oracle-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (asserts! (< new-fee u10000) err-invalid-data) ;; Max 10,000 micro-STX
        (var-set oracle-fee new-fee)
        (ok new-fee)
    )
)

(define-public (set-risk-threshold (new-threshold uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (asserts! (<= new-threshold u1000) err-invalid-risk-score)
        (var-set risk-threshold new-threshold)
        (ok new-threshold)
    )
)

;; Vehicle registration and management
(define-public (register-vehicle 
    (vehicle-id (string-ascii 64))
    (make-model (string-ascii 128))
    (year uint)
    (premium-rate uint)
)
    (begin
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-none (get-vehicle-info tx-sender)) err-vehicle-exists)
        (asserts! (and (>= year u1980) (<= year u2030)) err-invalid-data)
        (asserts! (> premium-rate u0) err-invalid-premium)
        
        (map-set vehicles tx-sender {
            owner: tx-sender,
            vehicle-id: vehicle-id,
            make-model: make-model,
            year: year,
            registration-date: burn-block-height,
            active: true,
            total-distance: u0,
            total-trips: u0,
            current-risk-score: u500, ;; Start with medium risk
            last-update: burn-block-height,
            premium-rate: premium-rate,
            policy-active: false
        })
        
        (var-set total-vehicles (+ (var-get total-vehicles) u1))
        (ok true)
    )
)

(define-public (activate-policy (vehicle principal))
    (let (
        (vehicle-info (unwrap! (get-vehicle-info vehicle) err-vehicle-not-found))
        (caller tx-sender)
    )
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-eq caller (get owner vehicle-info)) err-unauthorized)
        (asserts! (get active vehicle-info) err-invalid-vehicle)
        
        (map-set vehicles vehicle 
            (merge vehicle-info {policy-active: true})
        )
        (ok true)
    )
)

(define-public (deactivate-vehicle (vehicle principal))
    (let (
        (vehicle-info (unwrap! (get-vehicle-info vehicle) err-vehicle-not-found))
        (caller tx-sender)
    )
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-eq caller (get owner vehicle-info)) err-unauthorized)
        
        (map-set vehicles vehicle 
            (merge vehicle-info {active: false, policy-active: false})
        )
        (ok true)
    )
)

;; Telematics data submission
(define-public (submit-telematics-data
    (vehicle principal)
    (timestamp uint)
    (speed uint)
    (location-lat int)
    (location-lng int)
    (acceleration int)
    (braking-force int)
    (harsh-turns uint)
    (traffic-density uint)
    (weather-condition uint)
    (road-type uint)
    (time-of-day uint)
)
    (let (
        (vehicle-info (unwrap! (get-vehicle-info vehicle) err-vehicle-not-found))
        (oracle-fee-amount (var-get oracle-fee))
    )
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (get policy-active vehicle-info) err-unauthorized)
        (asserts! (> timestamp (get last-update vehicle-info)) err-invalid-timestamp)
        (asserts! (<= speed u300) err-invalid-data) ;; Max speed 300 km/h
        
        ;; Store telematics data
        (map-set telematics-data (tuple (vehicle vehicle) (timestamp timestamp)) {
            speed: speed,
            location-lat: location-lat,
            location-lng: location-lng,
            acceleration: acceleration,
            braking-force: braking-force,
            harsh-turns: harsh-turns,
            traffic-density: traffic-density,
            weather-condition: weather-condition,
            road-type: road-type,
            time-of-day: time-of-day
        })
        
        ;; Update vehicle info
        (map-set vehicles vehicle 
            (merge vehicle-info {
                last-update: timestamp,
                total-trips: (+ (get total-trips vehicle-info) u1)
            })
        )
        
        (ok true)
    )
)

;; Risk assessment calculation
(define-public (calculate-risk-score
    (vehicle principal)
    (period uint)
    (distance-driven uint)
)
    (let (
        (vehicle-info (unwrap! (get-vehicle-info vehicle) err-vehicle-not-found))
        (base-score u500)
        (speed-penalty (calculate-speed-penalty vehicle period))
        (behavior-penalty (calculate-behavior-penalty vehicle period))
        (environment-bonus (calculate-environment-bonus vehicle period))
        (final-score (+ (+ base-score speed-penalty) (- behavior-penalty environment-bonus)))
    )
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (get policy-active vehicle-info) err-unauthorized)
        (asserts! (> distance-driven u0) err-invalid-data)
        
        ;; Ensure score is within valid range
        (let (
            (clamped-score (if (> final-score u1000) u1000 (if (< final-score u0) u0 final-score)))
        )
            ;; Store risk assessment
            (map-set risk-assessments (tuple (vehicle vehicle) (period period)) {
                base-score: base-score,
                speed-score: speed-penalty,
                behavior-score: behavior-penalty,
                environment-score: environment-bonus,
                final-score: clamped-score,
                distance-driven: distance-driven,
                incidents: u0,
                assessment-timestamp: burn-block-height
            })
            
            ;; Update vehicle risk score
            (map-set vehicles vehicle 
                (merge vehicle-info {
                    current-risk-score: clamped-score,
                    total-distance: (+ (get total-distance vehicle-info) distance-driven)
                })
            )
            
            (var-set total-assessments (+ (var-get total-assessments) u1))
            (ok clamped-score)
        )
    )
)

;; Helper functions for risk calculation
(define-private (calculate-speed-penalty (vehicle principal) (period uint))
    u50 ;; Simplified calculation - in real implementation, analyze speed patterns
)

(define-private (calculate-behavior-penalty (vehicle principal) (period uint))
    u30 ;; Simplified calculation - in real implementation, analyze harsh events
)

(define-private (calculate-environment-bonus (vehicle principal) (period uint))
    u20 ;; Simplified calculation - in real implementation, analyze traffic/weather
)

;; Trip recording
(define-public (record-trip
    (vehicle principal)
    (start-time uint)
    (end-time uint)
    (distance uint)
    (avg-speed uint)
    (max-speed uint)
    (harsh-events uint)
    (fuel-efficiency uint)
)
    (let (
        (vehicle-info (unwrap! (get-vehicle-info vehicle) err-vehicle-not-found))
        (trip-id (var-get next-trip-id))
        (trip-risk-score (calculate-trip-risk-score avg-speed max-speed harsh-events))
    )
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (get policy-active vehicle-info) err-unauthorized)
        (asserts! (> end-time start-time) err-invalid-timestamp)
        (asserts! (> distance u0) err-invalid-data)
        
        (map-set trip-data (tuple (vehicle vehicle) (trip-id trip-id)) {
            start-time: start-time,
            end-time: end-time,
            distance: distance,
            avg-speed: avg-speed,
            max-speed: max-speed,
            harsh-events: harsh-events,
            risk-score: trip-risk-score,
            fuel-efficiency: fuel-efficiency
        })
        
        (var-set next-trip-id (+ trip-id u1))
        (ok trip-id)
    )
)

(define-private (calculate-trip-risk-score (avg-speed uint) (max-speed uint) (harsh-events uint))
    (let (
        (speed-factor (if (> avg-speed u100) u100 u50))
        (max-speed-factor (if (> max-speed u150) u150 u75))
        (event-factor (* harsh-events u25))
    )
        (+ (+ speed-factor max-speed-factor) event-factor)
    )
)

;; Traffic condition updates
(define-public (update-traffic-conditions
    (area-id uint)
    (density-level uint)
    (congestion-factor uint)
    (accident-reports uint)
    (weather-impact uint)
    (visibility uint)
    (road-conditions uint)
)
    (begin
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-eq tx-sender (var-get contract-owner)) err-owner-only)
        (asserts! (<= density-level u10) err-invalid-data)
        (asserts! (<= congestion-factor u10) err-invalid-data)
        
        (map-set traffic-conditions area-id {
            density-level: density-level,
            congestion-factor: congestion-factor,
            accident-reports: accident-reports,
            weather-impact: weather-impact,
            visibility: visibility,
            road-conditions: road-conditions,
            timestamp: burn-block-height
        })
        
        (ok true)
    )
)

;; title: vehicle-telematics-oracle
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

