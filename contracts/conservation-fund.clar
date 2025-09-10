;; Conservation Fund Smart Contract
;; Manages transparent funding for wildlife conservation projects
;; Features: fund registration, donations, multi-sig withdrawals, donor tracking

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_INVALID_AMOUNT (err u402))
(define-constant ERR_FUND_NOT_FOUND (err u404))
(define-constant ERR_INSUFFICIENT_FUNDS (err u405))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_SIGNATURE_COUNT (err u410))
(define-constant ERR_GOAL_REACHED (err u411))
(define-constant ERR_FUND_INACTIVE (err u412))
(define-constant MIN_DONATION u1000000) ;; 1 STX minimum
(define-constant MAX_SIGNERS u5)
(define-constant MIN_SIGNERS u2)

;; Data Variables
(define-data-var fund-counter uint u0)
(define-data-var total-funds-raised uint u0)

;; Fund Status Types
(define-constant FUND_ACTIVE u1)
(define-constant FUND_COMPLETED u2)
(define-constant FUND_CANCELLED u3)

;; Data Maps
;; Conservation Fund Registry
(define-map conservation-funds
  uint ;; fund-id
  {
    creator: principal,
    title: (string-utf8 100),
    description: (string-utf8 500),
    funding-goal: uint,
    current-funding: uint,
    creation-height: uint,
    deadline-height: uint,
    status: uint,
    required-signatures: uint,
    signers: (list 5 principal)
  }
)

;; Donation tracking per fund
(define-map fund-donations
  {fund-id: uint, donor: principal}
  {
    amount: uint,
    donation-height: uint
  }
)

;; Total donations per donor across all funds
(define-map donor-totals
  principal
  {total-donated: uint, funds-supported: uint}
)

;; Fund donor lists for easy querying
(define-map fund-donor-list
  uint ;; fund-id
  (list 500 principal)
)

;; Pending withdrawal requests (multi-sig)
(define-map withdrawal-requests
  uint ;; request-id
  {
    fund-id: uint,
    amount: uint,
    recipient: principal,
    reason: (string-utf8 200),
    signatures: (list 5 principal),
    signature-count: uint,
    created-height: uint,
    executed: bool
  }
)

(define-data-var withdrawal-counter uint u0)

;; Public Functions

;; Create a new conservation fund
(define-public (create-fund 
    (title (string-utf8 100))
    (description (string-utf8 500))
    (funding-goal uint)
    (deadline-blocks uint)
    (required-signatures uint)
    (signers (list 5 principal))
  )
  (let 
    (
      (fund-id (+ (var-get fund-counter) u1))
      (signer-count (len signers))
    )
    (asserts! (>= funding-goal MIN_DONATION) ERR_INVALID_AMOUNT)
    (asserts! (>= signer-count MIN_SIGNERS) ERR_INVALID_SIGNATURE_COUNT)
    (asserts! (<= signer-count MAX_SIGNERS) ERR_INVALID_SIGNATURE_COUNT)
    (asserts! (<= required-signatures signer-count) ERR_INVALID_SIGNATURE_COUNT)
    (asserts! (>= required-signatures MIN_SIGNERS) ERR_INVALID_SIGNATURE_COUNT)
    
    ;; Store fund details
    (map-set conservation-funds fund-id
      {
        creator: tx-sender,
        title: title,
        description: description,
        funding-goal: funding-goal,
        current-funding: u0,
        creation-height: block-height,
        deadline-height: (+ block-height deadline-blocks),
        status: FUND_ACTIVE,
        required-signatures: required-signatures,
        signers: signers
      }
    )
    
    ;; Initialize empty donor list
    (map-set fund-donor-list fund-id (list))
    
    ;; Update counter
    (var-set fund-counter fund-id)
    
    (ok fund-id)
  )
)

;; Donate to a conservation fund
(define-public (donate-to-fund (fund-id uint) (amount uint))
  (let 
    (
      (fund-data (unwrap! (map-get? conservation-funds fund-id) ERR_FUND_NOT_FOUND))
      (current-donation (default-to {amount: u0, donation-height: u0} 
                         (map-get? fund-donations {fund-id: fund-id, donor: tx-sender})))
      (donor-data (default-to {total-donated: u0, funds-supported: u0}
                   (map-get? donor-totals tx-sender)))
      (current-donors (default-to (list) (map-get? fund-donor-list fund-id)))
    )
    
    ;; Validation checks
    (asserts! (>= amount MIN_DONATION) ERR_INVALID_AMOUNT)
    (asserts! (is-eq (get status fund-data) FUND_ACTIVE) ERR_FUND_INACTIVE)
    (asserts! (< block-height (get deadline-height fund-data)) ERR_FUND_INACTIVE)
    (asserts! (< (get current-funding fund-data) (get funding-goal fund-data)) ERR_GOAL_REACHED)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update fund current funding
    (map-set conservation-funds fund-id
      (merge fund-data {current-funding: (+ (get current-funding fund-data) amount)})
    )
    
    ;; Update or create donation record
    (map-set fund-donations {fund-id: fund-id, donor: tx-sender}
      {
        amount: (+ (get amount current-donation) amount),
        donation-height: block-height
      }
    )
    
    ;; Update donor totals
    (map-set donor-totals tx-sender
      {
        total-donated: (+ (get total-donated donor-data) amount),
        funds-supported: (if (is-eq (get amount current-donation) u0)
                            (+ (get funds-supported donor-data) u1)
                            (get funds-supported donor-data))
      }
    )
    
    ;; Add donor to fund's donor list if first donation
    (if (is-eq (get amount current-donation) u0)
      (map-set fund-donor-list fund-id 
        (unwrap! (as-max-len? (append current-donors tx-sender) u500) ERR_INVALID_AMOUNT))
      true
    )
    
    ;; Update total funds raised globally
    (var-set total-funds-raised (+ (var-get total-funds-raised) amount))
    
    (ok amount)
  )
)

;; Request withdrawal (multi-sig)
(define-public (request-withdrawal 
    (fund-id uint)
    (amount uint)
    (recipient principal)
    (reason (string-utf8 200))
  )
  (let 
    (
      (fund-data (unwrap! (map-get? conservation-funds fund-id) ERR_FUND_NOT_FOUND))
      (request-id (+ (var-get withdrawal-counter) u1))
    )
    
    ;; Check if sender is authorized signer
    (asserts! (is-some (index-of (get signers fund-data) tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (<= amount (get current-funding fund-data)) ERR_INSUFFICIENT_FUNDS)
    
    ;; Create withdrawal request
    (map-set withdrawal-requests request-id
      {
        fund-id: fund-id,
        amount: amount,
        recipient: recipient,
        reason: reason,
        signatures: (list tx-sender),
        signature-count: u1,
        created-height: block-height,
        executed: false
      }
    )
    
    (var-set withdrawal-counter request-id)
    (ok request-id)
  )
)

;; Sign withdrawal request
(define-public (sign-withdrawal (request-id uint))
  (let 
    (
      (request-data (unwrap! (map-get? withdrawal-requests request-id) ERR_FUND_NOT_FOUND))
      (fund-data (unwrap! (map-get? conservation-funds (get fund-id request-data)) ERR_FUND_NOT_FOUND))
      (current-signatures (get signatures request-data))
    )
    
    ;; Validation
    (asserts! (is-some (index-of (get signers fund-data) tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (is-none (index-of current-signatures tx-sender)) ERR_ALREADY_EXISTS)
    (asserts! (not (get executed request-data)) ERR_FUND_INACTIVE)
    
    ;; Add signature
    (let 
      (
        (new-signatures (unwrap! (as-max-len? (append current-signatures tx-sender) u5) 
                                ERR_INVALID_SIGNATURE_COUNT))
        (new-sig-count (+ (get signature-count request-data) u1))
      )
      
      ;; Update request
      (map-set withdrawal-requests request-id
        (merge request-data 
          {
            signatures: new-signatures,
            signature-count: new-sig-count
          }
        )
      )
      
      ;; Execute if enough signatures
      (if (>= new-sig-count (get required-signatures fund-data))
        (execute-withdrawal request-id)
        (ok true)
      )
    )
  )
)

;; Execute withdrawal (internal)
(define-private (execute-withdrawal (request-id uint))
  (let 
    (
      (request-data (unwrap! (map-get? withdrawal-requests request-id) ERR_FUND_NOT_FOUND))
      (fund-data (unwrap! (map-get? conservation-funds (get fund-id request-data)) ERR_FUND_NOT_FOUND))
    )
    
    ;; Transfer funds
    (try! (as-contract (stx-transfer? (get amount request-data) tx-sender (get recipient request-data))))
    
    ;; Update fund balance
    (map-set conservation-funds (get fund-id request-data)
      (merge fund-data 
        {current-funding: (- (get current-funding fund-data) (get amount request-data))}
      )
    )
    
    ;; Mark request as executed
    (map-set withdrawal-requests request-id
      (merge request-data {executed: true})
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get fund details
(define-read-only (get-fund-info (fund-id uint))
  (map-get? conservation-funds fund-id)
)

;; Get donor's contribution to specific fund
(define-read-only (get-donation-info (fund-id uint) (donor principal))
  (map-get? fund-donations {fund-id: fund-id, donor: donor})
)

;; Get donor's total contributions
(define-read-only (get-donor-totals (donor principal))
  (map-get? donor-totals donor)
)

;; Get fund's donor list
(define-read-only (get-fund-donors (fund-id uint))
  (map-get? fund-donor-list fund-id)
)

;; Get withdrawal request info
(define-read-only (get-withdrawal-request (request-id uint))
  (map-get? withdrawal-requests request-id)
)

;; Get total number of funds created
(define-read-only (get-fund-count)
  (var-get fund-counter)
)

;; Get total funds raised across all campaigns
(define-read-only (get-total-funds-raised)
  (var-get total-funds-raised)
)

;; Check fund status and progress
(define-read-only (get-fund-progress (fund-id uint))
  (match (map-get? conservation-funds fund-id)
    fund-data 
    (ok {
      funding-progress: (/ (* (get current-funding fund-data) u100) (get funding-goal fund-data)),
      is-active: (and (is-eq (get status fund-data) FUND_ACTIVE) 
                     (< block-height (get deadline-height fund-data))),
      blocks-remaining: (if (> (get deadline-height fund-data) block-height)
                           (- (get deadline-height fund-data) block-height)
                           u0)
    })
    ERR_FUND_NOT_FOUND
  )
)
