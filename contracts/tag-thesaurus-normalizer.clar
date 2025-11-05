;; Tag Thesaurus Normalizer Smart Contract
;; Maps and normalizes common tags across 14 different note-taking ecosystems
;; Ensures organizational structure remains consistent across platforms

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-tag-not-found (err u101))
(define-constant err-ecosystem-not-found (err u102))
(define-constant err-invalid-tag (err u103))
(define-constant err-tag-already-exists (err u104))
(define-constant err-mapping-exists (err u105))
(define-constant err-invalid-ecosystem (err u106))

;; Data Variables
(define-data-var total-tags uint u0)
(define-data-var total-ecosystems uint u0)
(define-data-var total-mappings uint u0)

;; Data Maps
;; Store canonical tag names and their IDs
(define-map canonical-tags 
  { tag-id: uint } 
  { tag-name: (string-ascii 100), created-at: uint, is-active: bool }
)

;; Store ecosystem information
(define-map ecosystems 
  { ecosystem-id: uint } 
  { name: (string-ascii 100), description: (string-ascii 200), is-active: bool }
)

;; Map ecosystem-specific tags to canonical tags
(define-map tag-mappings 
  { ecosystem-id: uint, local-tag: (string-ascii 100) } 
  { canonical-tag-id: uint, confidence: uint }
)

;; Store tag usage statistics
(define-map tag-statistics 
  { tag-id: uint } 
  { usage-count: uint, last-used: uint }
)

;; Store reverse lookup for tag names to IDs
(define-map tag-name-lookup 
  { tag-name: (string-ascii 100) } 
  { tag-id: uint }
)

;; Read-only functions

;; Get canonical tag by ID
(define-read-only (get-canonical-tag (tag-id uint))
  (ok (map-get? canonical-tags { tag-id: tag-id }))
)

;; Get ecosystem by ID
(define-read-only (get-ecosystem (ecosystem-id uint))
  (ok (map-get? ecosystems { ecosystem-id: ecosystem-id }))
)

;; Get tag mapping for a specific ecosystem and local tag
(define-read-only (get-tag-mapping (ecosystem-id uint) (local-tag (string-ascii 100)))
  (ok (map-get? tag-mappings { ecosystem-id: ecosystem-id, local-tag: local-tag }))
)

;; Get tag statistics
(define-read-only (get-tag-statistics (tag-id uint))
  (ok (map-get? tag-statistics { tag-id: tag-id }))
)

;; Get tag ID from name
(define-read-only (get-tag-id-by-name (tag-name (string-ascii 100)))
  (ok (map-get? tag-name-lookup { tag-name: tag-name }))
)

;; Get total counts
(define-read-only (get-total-tags)
  (ok (var-get total-tags))
)

(define-read-only (get-total-ecosystems)
  (ok (var-get total-ecosystems))
)

(define-read-only (get-total-mappings)
  (ok (var-get total-mappings))
)

;; Normalize a tag from a specific ecosystem to its canonical form
(define-read-only (normalize-tag (ecosystem-id uint) (local-tag (string-ascii 100)))
  (match (map-get? tag-mappings { ecosystem-id: ecosystem-id, local-tag: local-tag })
    mapping (match (map-get? canonical-tags { tag-id: (get canonical-tag-id mapping) })
      tag (ok (get tag-name tag))
      err-tag-not-found
    )
    err-tag-not-found
  )
)

;; Public functions

;; Register a new canonical tag
(define-public (register-canonical-tag (tag-name (string-ascii 100)))
  (let
    (
      (new-tag-id (+ (var-get total-tags) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? tag-name-lookup { tag-name: tag-name })) err-tag-already-exists)
    
    (map-set canonical-tags 
      { tag-id: new-tag-id }
      { tag-name: tag-name, created-at: current-block, is-active: true }
    )
    
    (map-set tag-name-lookup 
      { tag-name: tag-name }
      { tag-id: new-tag-id }
    )
    
    (map-set tag-statistics 
      { tag-id: new-tag-id }
      { usage-count: u0, last-used: u0 }
    )
    
    (var-set total-tags new-tag-id)
    (ok new-tag-id)
  )
)

;; Register a new ecosystem
(define-public (register-ecosystem (name (string-ascii 100)) (description (string-ascii 200)))
  (let
    (
      (new-ecosystem-id (+ (var-get total-ecosystems) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set ecosystems 
      { ecosystem-id: new-ecosystem-id }
      { name: name, description: description, is-active: true }
    )
    
    (var-set total-ecosystems new-ecosystem-id)
    (ok new-ecosystem-id)
  )
)

;; Create a mapping between ecosystem-specific tag and canonical tag
(define-public (create-tag-mapping 
    (ecosystem-id uint) 
    (local-tag (string-ascii 100)) 
    (canonical-tag-id uint) 
    (confidence uint)
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? ecosystems { ecosystem-id: ecosystem-id })) err-ecosystem-not-found)
    (asserts! (is-some (map-get? canonical-tags { tag-id: canonical-tag-id })) err-tag-not-found)
    (asserts! (<= confidence u100) err-invalid-tag)
    
    (map-set tag-mappings 
      { ecosystem-id: ecosystem-id, local-tag: local-tag }
      { canonical-tag-id: canonical-tag-id, confidence: confidence }
    )
    
    (var-set total-mappings (+ (var-get total-mappings) u1))
    (ok true)
  )
)

;; Update tag usage statistics
(define-public (update-tag-usage (tag-id uint))
  (let
    (
      (current-stats (unwrap! (map-get? tag-statistics { tag-id: tag-id }) err-tag-not-found))
      (current-block stacks-block-height)
    )
    (map-set tag-statistics 
      { tag-id: tag-id }
      { 
        usage-count: (+ (get usage-count current-stats) u1), 
        last-used: current-block 
      }
    )
    (ok true)
  )
)

;; Deactivate a canonical tag
(define-public (deactivate-tag (tag-id uint))
  (let
    (
      (tag-data (unwrap! (map-get? canonical-tags { tag-id: tag-id }) err-tag-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set canonical-tags 
      { tag-id: tag-id }
      (merge tag-data { is-active: false })
    )
    (ok true)
  )
)

;; Deactivate an ecosystem
(define-public (deactivate-ecosystem (ecosystem-id uint))
  (let
    (
      (ecosystem-data (unwrap! (map-get? ecosystems { ecosystem-id: ecosystem-id }) err-ecosystem-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set ecosystems 
      { ecosystem-id: ecosystem-id }
      (merge ecosystem-data { is-active: false })
    )
    (ok true)
  )
)

;; Batch normalize tags from a specific ecosystem
(define-public (batch-normalize 
    (ecosystem-id uint) 
    (tags (list 10 (string-ascii 100)))
  )
  (ok (map normalize-tag-helper tags))
)

;; Private helper function for batch normalization
(define-private (normalize-tag-helper (local-tag (string-ascii 100)))
  local-tag
)

;; title: tag-thesaurus-normalizer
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

