;; title: ambulance-billing-coordinator
;; version: 1.0.0
;; summary: Ambulance billing medical necessity documentation system
;; description: Document medical necessity, support transport justification, submit insurance claims, appeal denials, and optimize reimbursement

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-data (err u105))
(define-constant err-claim-not-found (err u106))
(define-constant err-transport-not-found (err u107))
(define-constant err-appeal-not-allowed (err u108))

;; Claim status constants
(define-constant status-pending u1)
(define-constant status-submitted u2)
(define-constant status-under-review u3)
(define-constant status-approved u4)
(define-constant status-denied u5)
(define-constant status-appealed u6)
(define-constant status-paid u7)

;; data vars
(define-data-var transport-nonce uint u0)
(define-data-var claim-nonce uint u0)
(define-data-var appeal-nonce uint u0)
(define-data-var total-reimbursements uint u0)

;; data maps

;; Transport records with medical necessity documentation
(define-map transport-records
  { transport-id: uint }
  {
    provider: principal,
    patient-identifier: (string-ascii 64),
    transport-date: uint,
    origin-location: (string-ascii 128),
    destination-location: (string-ascii 128),
    transport-type: (string-ascii 32),
    mileage: uint,
    medical-necessity-score: uint,
    icd-10-code: (string-ascii 16),
    chief-complaint: (string-ascii 256),
    vital-signs-abnormal: bool,
    treatment-rendered: bool,
    created-at: uint
  }
)

;; Medical necessity indicators
(define-map necessity-indicators
  { transport-id: uint }
  {
    als-required: bool,
    cardiac-monitoring: bool,
    oxygen-administered: bool,
    iv-therapy: bool,
    immobilization: bool,
    patient-unstable: bool,
    time-critical: bool,
    documentation-complete: bool
  }
)

;; Insurance claims
(define-map insurance-claims
  { claim-id: uint }
  {
    transport-id: uint,
    provider: principal,
    payer-name: (string-ascii 128),
    policy-number: (string-ascii 64),
    claim-amount: uint,
    cpt-code: (string-ascii 16),
    submission-date: uint,
    status: uint,
    denial-reason: (optional (string-ascii 256)),
    processed-date: (optional uint)
  }
)

;; Appeals documentation
(define-map claim-appeals
  { appeal-id: uint }
  {
    claim-id: uint,
    appeal-date: uint,
    appeal-reason: (string-ascii 512),
    supporting-docs-hash: (string-ascii 64),
    appeal-status: uint,
    resolution-date: (optional uint)
  }
)

;; Reimbursement tracking
(define-map reimbursements
  { claim-id: uint }
  {
    payment-date: uint,
    amount-paid: uint,
    adjustment-amount: uint,
    payment-method: (string-ascii 32),
    recorded-by: principal
  }
)

;; Provider authorization
(define-map authorized-providers
  { provider: principal }
  { authorized: bool, registration-date: uint }
)

;; public functions

;; Register as authorized provider
(define-public (register-provider)
  (let
    (
      (provider tx-sender)
    )
    (ok (map-set authorized-providers
      { provider: provider }
      { authorized: true, registration-date: stacks-block-height }
    ))
  )
)

;; Create transport record with medical necessity documentation
(define-public (create-transport-record
    (patient-id (string-ascii 64))
    (transport-date uint)
    (origin (string-ascii 128))
    (destination (string-ascii 128))
    (transport-type (string-ascii 32))
    (mileage uint)
    (icd-10 (string-ascii 16))
    (complaint (string-ascii 256))
    (vitals-abnormal bool)
    (treatment bool)
  )
  (let
    (
      (transport-id (+ (var-get transport-nonce) u1))
      (provider tx-sender)
    )
    (asserts! (is-provider-authorized provider) err-unauthorized)
    (asserts! (> mileage u0) err-invalid-data)
    
    (map-set transport-records
      { transport-id: transport-id }
      {
        provider: provider,
        patient-identifier: patient-id,
        transport-date: transport-date,
        origin-location: origin,
        destination-location: destination,
        transport-type: transport-type,
        mileage: mileage,
        medical-necessity-score: u0,
        icd-10-code: icd-10,
        chief-complaint: complaint,
        vital-signs-abnormal: vitals-abnormal,
        treatment-rendered: treatment,
        created-at: stacks-block-height
      }
    )
    
    (var-set transport-nonce transport-id)
    (ok transport-id)
  )
)

;; Add medical necessity indicators
(define-public (add-medical-necessity
    (transport-id uint)
    (als bool)
    (cardiac bool)
    (oxygen bool)
    (iv bool)
    (immob bool)
    (unstable bool)
    (critical bool)
  )
  (let
    (
      (transport (unwrap! (map-get? transport-records { transport-id: transport-id }) err-transport-not-found))
      (provider tx-sender)
    )
    (asserts! (is-eq provider (get provider transport)) err-unauthorized)
    
    (map-set necessity-indicators
      { transport-id: transport-id }
      {
        als-required: als,
        cardiac-monitoring: cardiac,
        oxygen-administered: oxygen,
        iv-therapy: iv,
        immobilization: immob,
        patient-unstable: unstable,
        time-critical: critical,
        documentation-complete: true
      }
    )
    
    ;; Calculate medical necessity score
    (let
      (
        (score (+ 
          (if als u15 u0)
          (if cardiac u10 u0)
          (if oxygen u10 u0)
          (if iv u15 u0)
          (if immob u10 u0)
          (if unstable u20 u0)
          (if critical u20 u0)
        ))
      )
      (map-set transport-records
        { transport-id: transport-id }
        (merge transport { medical-necessity-score: score })
      )
      (ok score)
    )
  )
)

;; Submit insurance claim
(define-public (submit-claim
    (transport-id uint)
    (payer (string-ascii 128))
    (policy (string-ascii 64))
    (amount uint)
    (cpt (string-ascii 16))
  )
  (let
    (
      (claim-id (+ (var-get claim-nonce) u1))
      (transport (unwrap! (map-get? transport-records { transport-id: transport-id }) err-transport-not-found))
      (provider tx-sender)
    )
    (asserts! (is-eq provider (get provider transport)) err-unauthorized)
    (asserts! (> amount u0) err-invalid-data)
    
    (map-set insurance-claims
      { claim-id: claim-id }
      {
        transport-id: transport-id,
        provider: provider,
        payer-name: payer,
        policy-number: policy,
        claim-amount: amount,
        cpt-code: cpt,
        submission-date: stacks-block-height,
        status: status-submitted,
        denial-reason: none,
        processed-date: none
      }
    )
    
    (var-set claim-nonce claim-id)
    (ok claim-id)
  )
)

;; Update claim status
(define-public (update-claim-status
    (claim-id uint)
    (new-status uint)
    (denial-reason (optional (string-ascii 256)))
  )
  (let
    (
      (claim (unwrap! (map-get? insurance-claims { claim-id: claim-id }) err-claim-not-found))
    )
    (asserts! (is-eq tx-sender (get provider claim)) err-unauthorized)
    (asserts! (or 
      (is-eq new-status status-under-review)
      (is-eq new-status status-approved)
      (is-eq new-status status-denied)
      (is-eq new-status status-paid)
    ) err-invalid-status)
    
    (map-set insurance-claims
      { claim-id: claim-id }
      (merge claim {
        status: new-status,
        denial-reason: denial-reason,
        processed-date: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

;; File appeal for denied claim
(define-public (file-appeal
    (claim-id uint)
    (reason (string-ascii 512))
    (docs-hash (string-ascii 64))
  )
  (let
    (
      (appeal-id (+ (var-get appeal-nonce) u1))
      (claim (unwrap! (map-get? insurance-claims { claim-id: claim-id }) err-claim-not-found))
    )
    (asserts! (is-eq tx-sender (get provider claim)) err-unauthorized)
    (asserts! (is-eq (get status claim) status-denied) err-appeal-not-allowed)
    
    (map-set claim-appeals
      { appeal-id: appeal-id }
      {
        claim-id: claim-id,
        appeal-date: stacks-block-height,
        appeal-reason: reason,
        supporting-docs-hash: docs-hash,
        appeal-status: status-appealed,
        resolution-date: none
      }
    )
    
    ;; Update claim status to appealed
    (map-set insurance-claims
      { claim-id: claim-id }
      (merge claim { status: status-appealed })
    )
    
    (var-set appeal-nonce appeal-id)
    (ok appeal-id)
  )
)

;; Record reimbursement payment
(define-public (record-reimbursement
    (claim-id uint)
    (amount uint)
    (adjustment uint)
    (method (string-ascii 32))
  )
  (let
    (
      (claim (unwrap! (map-get? insurance-claims { claim-id: claim-id }) err-claim-not-found))
    )
    (asserts! (is-eq tx-sender (get provider claim)) err-unauthorized)
    (asserts! (> amount u0) err-invalid-data)
    
    (map-set reimbursements
      { claim-id: claim-id }
      {
        payment-date: stacks-block-height,
        amount-paid: amount,
        adjustment-amount: adjustment,
        payment-method: method,
        recorded-by: tx-sender
      }
    )
    
    ;; Update claim status to paid
    (map-set insurance-claims
      { claim-id: claim-id }
      (merge claim { status: status-paid })
    )
    
    ;; Update total reimbursements
    (var-set total-reimbursements (+ (var-get total-reimbursements) amount))
    (ok true)
  )
)

;; read only functions

;; Get transport record
(define-read-only (get-transport-record (transport-id uint))
  (map-get? transport-records { transport-id: transport-id })
)

;; Get medical necessity indicators
(define-read-only (get-necessity-indicators (transport-id uint))
  (map-get? necessity-indicators { transport-id: transport-id })
)

;; Get insurance claim
(define-read-only (get-claim (claim-id uint))
  (map-get? insurance-claims { claim-id: claim-id })
)

;; Get claim status
(define-read-only (get-claim-status (claim-id uint))
  (match (map-get? insurance-claims { claim-id: claim-id })
    claim (ok (get status claim))
    err-claim-not-found
  )
)

;; Get appeal
(define-read-only (get-appeal (appeal-id uint))
  (map-get? claim-appeals { appeal-id: appeal-id })
)

;; Get reimbursement
(define-read-only (get-reimbursement (claim-id uint))
  (map-get? reimbursements { claim-id: claim-id })
)

;; Get total reimbursements
(define-read-only (get-total-reimbursements)
  (ok (var-get total-reimbursements))
)

;; Validate medical necessity documentation
(define-read-only (validate-medical-necessity (transport-id uint))
  (match (map-get? necessity-indicators { transport-id: transport-id })
    indicators (ok (get documentation-complete indicators))
    (ok false)
  )
)

;; Check if provider is authorized
(define-read-only (is-provider-authorized (provider principal))
  (match (map-get? authorized-providers { provider: provider })
    record (get authorized record)
    false
  )
)

;; Get transport count
(define-read-only (get-transport-count)
  (ok (var-get transport-nonce))
)

;; Get claim count
(define-read-only (get-claim-count)
  (ok (var-get claim-nonce))
)

;; Get appeal count
(define-read-only (get-appeal-count)
  (ok (var-get appeal-nonce))
)

