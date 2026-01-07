;; Data Integrity Network - Core Contract
;; Validates and certifies the authenticity of public datasets through blockchain verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-dataset-not-found (err u101))
(define-constant err-dataset-exists (err u102))
(define-constant err-invalid-hash (err u103))
(define-constant err-insufficient-stake (err u104))
(define-constant err-already-verified (err u105))
(define-constant err-verification-not-found (err u106))
(define-constant err-dataset-not-verified (err u107))
(define-constant err-certificate-exists (err u108))
(define-constant err-certificate-not-found (err u109))
(define-constant err-verifier-not-registered (err u110))
(define-constant err-already-registered (err u111))
(define-constant err-invalid-consensus-threshold (err u112))
(define-constant err-verification-period-active (err u113))
(define-constant err-invalid-reputation (err u114))

(define-constant min-stake-amount u1000000)
(define-constant consensus-threshold u75)
(define-constant verification-period u144)
(define-constant reputation-starting-score u100)
(define-constant reputation-boost u10)
(define-constant reputation-penalty u20)

;; Data Variables
(define-data-var next-dataset-id uint u1)
(define-data-var next-certificate-id uint u1)
(define-data-var next-verification-id uint u1)
(define-data-var total-datasets uint u0)
(define-data-var total-verifiers uint u0)
(define-data-var total-certificates uint u0)

;; Data Maps
(define-map datasets
  uint
  {
    provider: principal,
    data-hash: (buff 32),
    metadata-url: (string-ascii 256),
    submission-height: uint,
    verification-status: (string-ascii 20),
    verification-score: uint,
    total-verifications: uint,
    positive-verifications: uint,
    is-certified: bool,
    last-updated: uint,
    access-count: uint
  }
)

(define-map verifiers
  principal
  {
    registration-height: uint,
    stake-amount: uint,
    reputation-score: uint,
    total-verifications: uint,
    accurate-verifications: uint,
    is-active: bool
  }
)

(define-map verifications
  uint
  {
    verifier: principal,
    dataset-id: uint,
    verification-hash: (buff 32),
    is-authentic: bool,
    verification-height: uint,
    weight: uint
  }
)

(define-map certificates
  uint
  {
    dataset-id: uint,
    issue-height: uint,
    expiry-height: uint,
    certification-hash: (buff 32),
    is-revoked: bool,
    revocation-reason: (optional (string-ascii 256))
  }
)

(define-map dataset-verifications
  { dataset-id: uint, verifier: principal }
  { verification-id: uint, timestamp: uint }
)

(define-map dataset-certificates
  uint
  uint
)

(define-map verifier-stakes
  principal
  uint
)

;; Read-only functions
(define-read-only (get-dataset (dataset-id uint))
  (ok (map-get? datasets dataset-id))
)

(define-read-only (get-verifier (verifier principal))
  (ok (map-get? verifiers verifier))
)

(define-read-only (get-verification (verification-id uint))
  (ok (map-get? verifications verification-id))
)

(define-read-only (get-certificate (certificate-id uint))
  (ok (map-get? certificates certificate-id))
)

(define-read-only (get-dataset-certificate (dataset-id uint))
  (ok (map-get? dataset-certificates dataset-id))
)

(define-read-only (get-verifier-stake (verifier principal))
  (ok (default-to u0 (map-get? verifier-stakes verifier)))
)

(define-read-only (has-verified (dataset-id uint) (verifier principal))
  (ok (is-some (map-get? dataset-verifications { dataset-id: dataset-id, verifier: verifier })))
)

(define-read-only (get-verification-score (dataset-id uint))
  (match (map-get? datasets dataset-id)
    dataset-data (ok (get verification-score dataset-data))
    err-dataset-not-found
  )
)

(define-read-only (calculate-consensus-percentage (positive uint) (total uint))
  (if (is-eq total u0)
    (ok u0)
    (ok (/ (* positive u100) total))
  )
)

(define-read-only (is-dataset-certified (dataset-id uint))
  (match (map-get? datasets dataset-id)
    dataset-data (ok (get is-certified dataset-data))
    err-dataset-not-found
  )
)

(define-read-only (get-total-datasets)
  (ok (var-get total-datasets))
)

(define-read-only (get-total-verifiers)
  (ok (var-get total-verifiers))
)

(define-read-only (get-total-certificates)
  (ok (var-get total-certificates))
)

(define-read-only (get-verifier-reputation (verifier principal))
  (match (map-get? verifiers verifier)
    verifier-data (ok (get reputation-score verifier-data))
    err-verifier-not-registered
  )
)

;; Public functions
(define-public (register-verifier (stake-amount uint))
  (let
    (
      (verifier tx-sender)
    )
    (asserts! (>= stake-amount min-stake-amount) err-insufficient-stake)
    (asserts! (is-none (map-get? verifiers verifier)) err-already-registered)
    
    (map-set verifiers verifier {
      registration-height: stacks-block-height,
      stake-amount: stake-amount,
      reputation-score: reputation-starting-score,
      total-verifications: u0,
      accurate-verifications: u0,
      is-active: true
    })
    
    (map-set verifier-stakes verifier stake-amount)
    (var-set total-verifiers (+ (var-get total-verifiers) u1))
    
    (ok true)
  )
)

(define-public (submit-dataset (data-hash (buff 32)) (metadata-url (string-ascii 256)))
  (let
    (
      (dataset-id (var-get next-dataset-id))
      (provider tx-sender)
    )
    (asserts! (> (len data-hash) u0) err-invalid-hash)
    
    (map-set datasets dataset-id {
      provider: provider,
      data-hash: data-hash,
      metadata-url: metadata-url,
      submission-height: stacks-block-height,
      verification-status: "pending",
      verification-score: u0,
      total-verifications: u0,
      positive-verifications: u0,
      is-certified: false,
      last-updated: stacks-block-height,
      access-count: u0
    })
    
    (var-set next-dataset-id (+ dataset-id u1))
    (var-set total-datasets (+ (var-get total-datasets) u1))
    
    (ok dataset-id)
  )
)

(define-public (verify-dataset (dataset-id uint) (verification-hash (buff 32)) (is-authentic bool))
  (let
    (
      (verifier tx-sender)
      (verification-id (var-get next-verification-id))
      (verifier-data (unwrap! (map-get? verifiers verifier) err-verifier-not-registered))
      (dataset-data (unwrap! (map-get? datasets dataset-id) err-dataset-not-found))
      (stake-weight (get stake-amount verifier-data))
    )
    (asserts! (get is-active verifier-data) err-not-authorized)
    (asserts! (is-none (map-get? dataset-verifications { dataset-id: dataset-id, verifier: verifier })) err-already-verified)
    
    (map-set verifications verification-id {
      verifier: verifier,
      dataset-id: dataset-id,
      verification-hash: verification-hash,
      is-authentic: is-authentic,
      verification-height: stacks-block-height,
      weight: stake-weight
    })
    
    (map-set dataset-verifications 
      { dataset-id: dataset-id, verifier: verifier }
      { verification-id: verification-id, timestamp: stacks-block-height }
    )
    
    (let
      (
        (new-total (+ (get total-verifications dataset-data) u1))
        (new-positive (if is-authentic 
                        (+ (get positive-verifications dataset-data) u1)
                        (get positive-verifications dataset-data)))
        (new-score (/ (* new-positive u100) new-total))
      )
      (map-set datasets dataset-id (merge dataset-data {
        total-verifications: new-total,
        positive-verifications: new-positive,
        verification-score: new-score,
        verification-status: (if (>= new-score consensus-threshold) "verified" "disputed"),
        last-updated: stacks-block-height
      }))
    )
    
    (map-set verifiers verifier (merge verifier-data {
      total-verifications: (+ (get total-verifications verifier-data) u1)
    }))
    
    (var-set next-verification-id (+ verification-id u1))
    
    (ok verification-id)
  )
)

(define-public (issue-certificate (dataset-id uint) (expiry-blocks uint))
  (let
    (
      (certificate-id (var-get next-certificate-id))
      (dataset-data (unwrap! (map-get? datasets dataset-id) err-dataset-not-found))
      (cert-hash (get data-hash dataset-data))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (asserts! (>= (get verification-score dataset-data) consensus-threshold) err-dataset-not-verified)
    (asserts! (not (get is-certified dataset-data)) err-certificate-exists)
    
    (map-set certificates certificate-id {
      dataset-id: dataset-id,
      issue-height: stacks-block-height,
      expiry-height: (+ stacks-block-height expiry-blocks),
      certification-hash: cert-hash,
      is-revoked: false,
      revocation-reason: none
    })
    
    (map-set dataset-certificates dataset-id certificate-id)
    
    (map-set datasets dataset-id (merge dataset-data {
      is-certified: true,
      verification-status: "certified"
    }))
    
    (var-set next-certificate-id (+ certificate-id u1))
    (var-set total-certificates (+ (var-get total-certificates) u1))
    
    (ok certificate-id)
  )
)

(define-public (revoke-certificate (certificate-id uint) (reason (string-ascii 256)))
  (let
    (
      (cert-data (unwrap! (map-get? certificates certificate-id) err-certificate-not-found))
      (dataset-id (get dataset-id cert-data))
      (dataset-data (unwrap! (map-get? datasets dataset-id) err-dataset-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (asserts! (not (get is-revoked cert-data)) err-certificate-not-found)
    
    (map-set certificates certificate-id (merge cert-data {
      is-revoked: true,
      revocation-reason: (some reason)
    }))
    
    (map-set datasets dataset-id (merge dataset-data {
      is-certified: false,
      verification-status: "revoked"
    }))
    
    (ok true)
  )
)

(define-public (update-verifier-reputation (verifier principal) (was-accurate bool))
  (let
    (
      (verifier-data (unwrap! (map-get? verifiers verifier) err-verifier-not-registered))
      (current-reputation (get reputation-score verifier-data))
      (new-reputation (if was-accurate
                        (+ current-reputation reputation-boost)
                        (if (>= current-reputation reputation-penalty)
                          (- current-reputation reputation-penalty)
                          u0)))
      (new-accurate (if was-accurate
                      (+ (get accurate-verifications verifier-data) u1)
                      (get accurate-verifications verifier-data)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    
    (map-set verifiers verifier (merge verifier-data {
      reputation-score: new-reputation,
      accurate-verifications: new-accurate
    }))
    
    (ok new-reputation)
  )
)

(define-public (increment-dataset-access (dataset-id uint))
  (let
    (
      (dataset-data (unwrap! (map-get? datasets dataset-id) err-dataset-not-found))
    )
    (map-set datasets dataset-id (merge dataset-data {
      access-count: (+ (get access-count dataset-data) u1)
    }))
    
    (ok true)
  )
)

(define-public (update-verifier-stake (additional-stake uint))
  (let
    (
      (verifier tx-sender)
      (verifier-data (unwrap! (map-get? verifiers verifier) err-verifier-not-registered))
      (current-stake (get stake-amount verifier-data))
      (new-stake (+ current-stake additional-stake))
    )
    (map-set verifiers verifier (merge verifier-data {
      stake-amount: new-stake
    }))
    
    (map-set verifier-stakes verifier new-stake)
    
    (ok new-stake)
  )
)

(define-public (deactivate-verifier)
  (let
    (
      (verifier tx-sender)
      (verifier-data (unwrap! (map-get? verifiers verifier) err-verifier-not-registered))
    )
    (map-set verifiers verifier (merge verifier-data {
      is-active: false
    }))
    
    (ok true)
  )
)

(define-public (reactivate-verifier)
  (let
    (
      (verifier tx-sender)
      (verifier-data (unwrap! (map-get? verifiers verifier) err-verifier-not-registered))
    )
    (asserts! (>= (get stake-amount verifier-data) min-stake-amount) err-insufficient-stake)
    
    (map-set verifiers verifier (merge verifier-data {
      is-active: true
    }))
    
    (ok true)
  )
)

;; title: data-integrity-core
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

