;; Impact Tracker Smart Contract
;; Tracks verified conservation project impacts and outcomes
;; Features: project registration, metric updates, verifier approvals, public transparency

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_INVALID_DATA (err u402))
(define-constant ERR_PROJECT_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_ALREADY_VERIFIED (err u410))
(define-constant ERR_INSUFFICIENT_VERIFICATIONS (err u411))
(define-constant ERR_PROJECT_INACTIVE (err u412))
(define-constant ERR_INVALID_METRIC (err u413))
(define-constant MIN_VERIFIERS_REQUIRED u2)
(define-constant MAX_VERIFIERS u10)
(define-constant MAX_METRICS_PER_PROJECT u20)

;; Data Variables
(define-data-var project-counter uint u0)
(define-data-var verifier-counter uint u0)
(define-data-var total-verified-impact uint u0)

;; Project Status Types
(define-constant PROJECT_ACTIVE u1)
(define-constant PROJECT_COMPLETED u2)
(define-constant PROJECT_SUSPENDED u3)

;; Impact Metric Types
(define-constant ANIMALS_PROTECTED u1)
(define-constant HABITAT_RESTORED u2)
(define-constant POACHING_PREVENTED u3)
(define-constant COMMUNITY_ENGAGED u4)
(define-constant RESEARCH_CONDUCTED u5)

;; Data Maps
;; Conservation Project Registry
(define-map conservation-projects
  uint ;; project-id
  {
    creator: principal,
    organization: (string-utf8 100),
    title: (string-utf8 150),
    description: (string-utf8 500),
    location: (string-utf8 100),
    start-height: uint,
    end-height: uint,
    status: uint,
    required-verifications: uint,
    total-metrics: uint
  }
)

;; Project Impact Metrics
(define-map project-metrics
  {project-id: uint, metric-type: uint}
  {
    target-value: uint,
    current-value: uint,
    unit: (string-utf8 20),
    last-updated: uint,
    verification-count: uint,
    is-verified: bool
  }
)

;; Authorized Verifiers
(define-map authorized-verifiers
  principal
  {
    verifier-id: uint,
    organization: (string-utf8 100),
    reputation-score: uint,
    total-verifications: uint,
    is-active: bool,
    registered-height: uint
  }
)

;; Metric Verification Records
(define-map metric-verifications
  {project-id: uint, metric-type: uint, verifier: principal}
  {
    verified-value: uint,
    verification-height: uint,
    notes: (string-utf8 200),
    is-approved: bool
  }
)

;; Project Verifier List
(define-map project-verifiers
  uint ;; project-id
  (list 10 principal)
)

;; Verification Status Tracking
(define-map verification-status
  {project-id: uint, metric-type: uint}
  {
    pending-verifications: uint,
    approved-verifications: uint,
    rejected-verifications: uint,
    consensus-value: uint,
    is-consensus-reached: bool
  }
)

;; Project Impact Summary
(define-map project-impact-summary
  uint ;; project-id
  {
    total-animals-protected: uint,
    total-habitat-restored: uint,
    total-poaching-prevented: uint,
    total-community-engaged: uint,
    total-research-conducted: uint,
    verification-percentage: uint,
    last-update-height: uint
  }
)

;; Public Functions

;; Register a new conservation project
(define-public (register-project
    (organization (string-utf8 100))
    (title (string-utf8 150))
    (description (string-utf8 500))
    (location (string-utf8 100))
    (duration-blocks uint)
    (required-verifications uint)
  )
  (let 
    (
      (project-id (+ (var-get project-counter) u1))
    )
    
    ;; Validation
    (asserts! (>= required-verifications MIN_VERIFIERS_REQUIRED) ERR_INSUFFICIENT_VERIFICATIONS)
    (asserts! (<= required-verifications MAX_VERIFIERS) ERR_INSUFFICIENT_VERIFICATIONS)
    (asserts! (> duration-blocks u0) ERR_INVALID_DATA)
    
    ;; Store project details
    (map-set conservation-projects project-id
      {
        creator: tx-sender,
        organization: organization,
        title: title,
        description: description,
        location: location,
        start-height: block-height,
        end-height: (+ block-height duration-blocks),
        status: PROJECT_ACTIVE,
        required-verifications: required-verifications,
        total-metrics: u0
      }
    )
    
    ;; Initialize empty verifier list
    (map-set project-verifiers project-id (list))
    
    ;; Initialize impact summary
    (map-set project-impact-summary project-id
      {
        total-animals-protected: u0,
        total-habitat-restored: u0,
        total-poaching-prevented: u0,
        total-community-engaged: u0,
        total-research-conducted: u0,
        verification-percentage: u0,
        last-update-height: block-height
      }
    )
    
    ;; Update counter
    (var-set project-counter project-id)
    
    (ok project-id)
  )
)

;; Register as an authorized verifier
(define-public (register-verifier (organization (string-utf8 100)))
  (let 
    (
      (verifier-id (+ (var-get verifier-counter) u1))
    )
    
    ;; Check if already registered
    (asserts! (is-none (map-get? authorized-verifiers tx-sender)) ERR_ALREADY_EXISTS)
    
    ;; Register verifier
    (map-set authorized-verifiers tx-sender
      {
        verifier-id: verifier-id,
        organization: organization,
        reputation-score: u100, ;; Starting reputation
        total-verifications: u0,
        is-active: true,
        registered-height: block-height
      }
    )
    
    (var-set verifier-counter verifier-id)
    (ok verifier-id)
  )
)

;; Add impact metric to project
(define-public (add-project-metric
    (project-id uint)
    (metric-type uint)
    (target-value uint)
    (unit (string-utf8 20))
  )
  (let 
    (
      (project-data (unwrap! (map-get? conservation-projects project-id) ERR_PROJECT_NOT_FOUND))
      (existing-metric (map-get? project-metrics {project-id: project-id, metric-type: metric-type}))
    )
    
    ;; Validation
    (asserts! (is-eq (get creator project-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status project-data) PROJECT_ACTIVE) ERR_PROJECT_INACTIVE)
    (asserts! (is-none existing-metric) ERR_ALREADY_EXISTS)
    (asserts! (<= metric-type u5) ERR_INVALID_METRIC)
    (asserts! (>= metric-type u1) ERR_INVALID_METRIC)
    (asserts! (< (get total-metrics project-data) MAX_METRICS_PER_PROJECT) ERR_INVALID_DATA)
    
    ;; Add metric
    (map-set project-metrics {project-id: project-id, metric-type: metric-type}
      {
        target-value: target-value,
        current-value: u0,
        unit: unit,
        last-updated: block-height,
        verification-count: u0,
        is-verified: false
      }
    )
    
    ;; Initialize verification status
    (map-set verification-status {project-id: project-id, metric-type: metric-type}
      {
        pending-verifications: u0,
        approved-verifications: u0,
        rejected-verifications: u0,
        consensus-value: u0,
        is-consensus-reached: false
      }
    )
    
    ;; Update project metrics count
    (map-set conservation-projects project-id
      (merge project-data {total-metrics: (+ (get total-metrics project-data) u1)})
    )
    
    (ok true)
  )
)

;; Update impact metric value
(define-public (update-metric-value
    (project-id uint)
    (metric-type uint)
    (new-value uint)
  )
  (let 
    (
      (project-data (unwrap! (map-get? conservation-projects project-id) ERR_PROJECT_NOT_FOUND))
      (metric-data (unwrap! (map-get? project-metrics {project-id: project-id, metric-type: metric-type}) 
                           ERR_INVALID_METRIC))
    )
    
    ;; Validation
    (asserts! (is-eq (get creator project-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status project-data) PROJECT_ACTIVE) ERR_PROJECT_INACTIVE)
    
    ;; Update metric
    (map-set project-metrics {project-id: project-id, metric-type: metric-type}
      (merge metric-data 
        {
          current-value: new-value,
          last-updated: block-height,
          is-verified: false,
          verification-count: u0
        }
      )
    )
    
    ;; Reset verification status for new value
    (map-set verification-status {project-id: project-id, metric-type: metric-type}
      {
        pending-verifications: u0,
        approved-verifications: u0,
        rejected-verifications: u0,
        consensus-value: u0,
        is-consensus-reached: false
      }
    )
    
    (ok true)
  )
)

;; Verify impact metric
(define-public (verify-metric
    (project-id uint)
    (metric-type uint)
    (verified-value uint)
    (notes (string-utf8 200))
    (approve bool)
  )
  (let 
    (
      (project-data (unwrap! (map-get? conservation-projects project-id) ERR_PROJECT_NOT_FOUND))
      (metric-data (unwrap! (map-get? project-metrics {project-id: project-id, metric-type: metric-type})
                           ERR_INVALID_METRIC))
      (verifier-data (unwrap! (map-get? authorized-verifiers tx-sender) ERR_UNAUTHORIZED))
      (existing-verification (map-get? metric-verifications 
                             {project-id: project-id, metric-type: metric-type, verifier: tx-sender}))
      (status-data (unwrap! (map-get? verification-status {project-id: project-id, metric-type: metric-type})
                           ERR_INVALID_METRIC))
    )
    
    ;; Validation
    (asserts! (get is-active verifier-data) ERR_UNAUTHORIZED)
    (asserts! (is-none existing-verification) ERR_ALREADY_EXISTS)
    (asserts! (not (get is-verified metric-data)) ERR_ALREADY_VERIFIED)
    
    ;; Record verification
    (map-set metric-verifications {project-id: project-id, metric-type: metric-type, verifier: tx-sender}
      {
        verified-value: verified-value,
        verification-height: block-height,
        notes: notes,
        is-approved: approve
      }
    )
    
    ;; Update verification status
    (let 
      (
        (new-approved (if approve (+ (get approved-verifications status-data) u1)
                                 (get approved-verifications status-data)))
        (new-rejected (if approve (get rejected-verifications status-data)
                                 (+ (get rejected-verifications status-data) u1)))
        (new-pending (+ (get pending-verifications status-data) u1))
      )
      
      (map-set verification-status {project-id: project-id, metric-type: metric-type}
        (merge status-data 
          {
            pending-verifications: new-pending,
            approved-verifications: new-approved,
            rejected-verifications: new-rejected
          }
        )
      )
      
      ;; Check if consensus reached
      (if (>= new-approved (get required-verifications project-data))
        (finalize-metric-verification project-id metric-type verified-value)
        (ok true)
      )
    )
  )
)

;; Finalize metric verification (internal)
(define-private (finalize-metric-verification (project-id uint) (metric-type uint) (consensus-value uint))
  (let 
    (
      (metric-data (unwrap! (map-get? project-metrics {project-id: project-id, metric-type: metric-type})
                           ERR_INVALID_METRIC))
      (status-data (unwrap! (map-get? verification-status {project-id: project-id, metric-type: metric-type})
                           ERR_INVALID_METRIC))
      (impact-summary (unwrap! (map-get? project-impact-summary project-id) ERR_PROJECT_NOT_FOUND))
    )
    
    ;; Mark metric as verified
    (map-set project-metrics {project-id: project-id, metric-type: metric-type}
      (merge metric-data 
        {
          is-verified: true,
          verification-count: (get approved-verifications status-data)
        }
      )
    )
    
    ;; Update verification status
    (map-set verification-status {project-id: project-id, metric-type: metric-type}
      (merge status-data 
        {
          consensus-value: consensus-value,
          is-consensus-reached: true
        }
      )
    )
    
    ;; Update impact summary based on metric type
    (let 
      (
        (updated-summary
          (if (is-eq metric-type ANIMALS_PROTECTED)
            (merge impact-summary {total-animals-protected: (+ (get total-animals-protected impact-summary) consensus-value)})
            (if (is-eq metric-type HABITAT_RESTORED)
              (merge impact-summary {total-habitat-restored: (+ (get total-habitat-restored impact-summary) consensus-value)})
              (if (is-eq metric-type POACHING_PREVENTED)
                (merge impact-summary {total-poaching-prevented: (+ (get total-poaching-prevented impact-summary) consensus-value)})
                (if (is-eq metric-type COMMUNITY_ENGAGED)
                  (merge impact-summary {total-community-engaged: (+ (get total-community-engaged impact-summary) consensus-value)})
                  (merge impact-summary {total-research-conducted: (+ (get total-research-conducted impact-summary) consensus-value)})
                )
              )
            )
          )
        )
      )
      
      (map-set project-impact-summary project-id
        (merge updated-summary {last-update-height: block-height})
      )
    )
    
    ;; Update global verified impact
    (var-set total-verified-impact (+ (var-get total-verified-impact) consensus-value))
    
    (ok true)
  )
)

;; Read-only Functions

;; Get project information
(define-read-only (get-project-info (project-id uint))
  (map-get? conservation-projects project-id)
)

;; Get project impact summary
(define-read-only (get-project-impact (project-id uint))
  (map-get? project-impact-summary project-id)
)

;; Get specific metric information
(define-read-only (get-metric-info (project-id uint) (metric-type uint))
  (map-get? project-metrics {project-id: project-id, metric-type: metric-type})
)

;; Get verification status
(define-read-only (get-verification-status (project-id uint) (metric-type uint))
  (map-get? verification-status {project-id: project-id, metric-type: metric-type})
)

;; Get verifier information
(define-read-only (get-verifier-info (verifier principal))
  (map-get? authorized-verifiers verifier)
)

;; Get verification record
(define-read-only (get-verification-record (project-id uint) (metric-type uint) (verifier principal))
  (map-get? metric-verifications {project-id: project-id, metric-type: metric-type, verifier: verifier})
)

;; Get total projects count
(define-read-only (get-project-count)
  (var-get project-counter)
)

;; Get total verified impact
(define-read-only (get-total-verified-impact)
  (var-get total-verified-impact)
)

;; Get project verifier list
(define-read-only (get-project-verifiers (project-id uint))
  (map-get? project-verifiers project-id)
)

;; Check if metric is fully verified
(define-read-only (is-metric-verified (project-id uint) (metric-type uint))
  (match (map-get? project-metrics {project-id: project-id, metric-type: metric-type})
    metric-data (ok (get is-verified metric-data))
    ERR_INVALID_METRIC
  )
)

;; Get project verification progress
(define-read-only (get-project-verification-progress (project-id uint))
  (match (map-get? conservation-projects project-id)
    project-data
    (let 
      (
        (total-metrics (get total-metrics project-data))
        (verified-metrics (fold count-verified-metrics 
                               (list u1 u2 u3 u4 u5) 
                               {project-id: project-id, count: u0}))
      )
      (ok {
        total-metrics: total-metrics,
        verified-metrics: (get count verified-metrics),
        verification-percentage: (if (> total-metrics u0)
                                   (/ (* (get count verified-metrics) u100) total-metrics)
                                   u0)
      })
    )
    ERR_PROJECT_NOT_FOUND
  )
)

;; Helper function for counting verified metrics
(define-private (count-verified-metrics (metric-type uint) (acc {project-id: uint, count: uint}))
  (match (map-get? project-metrics {project-id: (get project-id acc), metric-type: metric-type})
    metric-data
    (if (get is-verified metric-data)
      {project-id: (get project-id acc), count: (+ (get count acc) u1)}
      acc
    )
    acc
  )
)
