;; Markdown Attachment Archaeologist Smart Contract
;; Excavates and recovers lost PNG references in markdown documents
;; Handles versioned file names like final-final-v7.png

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-attachment-not-found (err u201))
(define-constant err-document-not-found (err u202))
(define-constant err-invalid-path (err u203))
(define-constant err-already-exists (err u204))
(define-constant err-invalid-status (err u205))
(define-constant err-reference-not-found (err u206))

;; Data Variables
(define-data-var total-documents uint u0)
(define-data-var total-attachments uint u0)
(define-data-var total-references uint u0)
(define-data-var total-recovered uint u0)

;; Data Maps

;; Store document information
(define-map documents 
  { document-id: uint } 
  { 
    title: (string-ascii 200), 
    path: (string-ascii 300), 
    created-at: uint, 
    last-scanned: uint,
    reference-count: uint,
    broken-count: uint
  }
)

;; Store attachment metadata
(define-map attachments 
  { attachment-id: uint } 
  { 
    filename: (string-ascii 200), 
    original-path: (string-ascii 300),
    current-path: (string-ascii 300),
    file-hash: (buff 32),
    status: (string-ascii 20),
    created-at: uint
  }
)

;; Store references between documents and attachments
(define-map attachment-references 
  { reference-id: uint } 
  { 
    document-id: uint, 
    attachment-id: uint,
    referenced-path: (string-ascii 300),
    line-number: uint,
    is-broken: bool,
    discovered-at: uint
  }
)

;; Store versioned file patterns for pattern matching
(define-map file-patterns 
  { pattern-id: uint } 
  { 
    base-name: (string-ascii 150), 
    version-suffix: (string-ascii 50),
    match-count: uint
  }
)

;; Store recovery history
(define-map recovery-log 
  { recovery-id: uint } 
  { 
    reference-id: uint,
    old-path: (string-ascii 300),
    new-path: (string-ascii 300),
    recovered-at: uint,
    recovered-by: principal
  }
)

;; Document title to ID lookup
(define-map document-lookup 
  { title: (string-ascii 200) } 
  { document-id: uint }
)

;; Read-only functions

;; Get document by ID
(define-read-only (get-document (document-id uint))
  (ok (map-get? documents { document-id: document-id }))
)

;; Get attachment by ID
(define-read-only (get-attachment (attachment-id uint))
  (ok (map-get? attachments { attachment-id: attachment-id }))
)

;; Get reference by ID
(define-read-only (get-reference (reference-id uint))
  (ok (map-get? attachment-references { reference-id: reference-id }))
)

;; Get file pattern by ID
(define-read-only (get-file-pattern (pattern-id uint))
  (ok (map-get? file-patterns { pattern-id: pattern-id }))
)

;; Get recovery log entry
(define-read-only (get-recovery-log (recovery-id uint))
  (ok (map-get? recovery-log { recovery-id: recovery-id }))
)

;; Get document ID by title
(define-read-only (get-document-id-by-title (title (string-ascii 200)))
  (ok (map-get? document-lookup { title: title }))
)

;; Get total statistics
(define-read-only (get-statistics)
  (ok {
    total-documents: (var-get total-documents),
    total-attachments: (var-get total-attachments),
    total-references: (var-get total-references),
    total-recovered: (var-get total-recovered)
  })
)

;; Check if a document has broken references
(define-read-only (has-broken-references (document-id uint))
  (match (map-get? documents { document-id: document-id })
    doc (ok (> (get broken-count doc) u0))
    err-document-not-found
  )
)

;; Public functions

;; Register a new document
(define-public (register-document 
    (title (string-ascii 200)) 
    (path (string-ascii 300))
  )
  (let
    (
      (new-document-id (+ (var-get total-documents) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-none (map-get? document-lookup { title: title })) err-already-exists)
    
    (map-set documents 
      { document-id: new-document-id }
      { 
        title: title, 
        path: path, 
        created-at: current-block, 
        last-scanned: u0,
        reference-count: u0,
        broken-count: u0
      }
    )
    
    (map-set document-lookup 
      { title: title }
      { document-id: new-document-id }
    )
    
    (var-set total-documents new-document-id)
    (ok new-document-id)
  )
)

;; Register a new attachment
(define-public (register-attachment 
    (filename (string-ascii 200)) 
    (original-path (string-ascii 300))
    (current-path (string-ascii 300))
    (file-hash (buff 32))
    (status (string-ascii 20))
  )
  (let
    (
      (new-attachment-id (+ (var-get total-attachments) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set attachments 
      { attachment-id: new-attachment-id }
      { 
        filename: filename, 
        original-path: original-path,
        current-path: current-path,
        file-hash: file-hash,
        status: status,
        created-at: current-block
      }
    )
    
    (var-set total-attachments new-attachment-id)
    (ok new-attachment-id)
  )
)

;; Create a reference between document and attachment
(define-public (create-reference 
    (document-id uint) 
    (attachment-id uint)
    (referenced-path (string-ascii 300))
    (line-number uint)
    (is-broken bool)
  )
  (let
    (
      (new-reference-id (+ (var-get total-references) u1))
      (current-block stacks-block-height)
      (doc (unwrap! (map-get? documents { document-id: document-id }) err-document-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? attachments { attachment-id: attachment-id })) err-attachment-not-found)
    
    (map-set attachment-references 
      { reference-id: new-reference-id }
      { 
        document-id: document-id, 
        attachment-id: attachment-id,
        referenced-path: referenced-path,
        line-number: line-number,
        is-broken: is-broken,
        discovered-at: current-block
      }
    )
    
    ;; Update document reference counts
    (map-set documents 
      { document-id: document-id }
      (merge doc {
        reference-count: (+ (get reference-count doc) u1),
        broken-count: (if is-broken 
          (+ (get broken-count doc) u1) 
          (get broken-count doc)
        ),
        last-scanned: current-block
      })
    )
    
    (var-set total-references new-reference-id)
    (ok new-reference-id)
  )
)

;; Register a file pattern for matching
(define-public (register-file-pattern 
    (base-name (string-ascii 150)) 
    (version-suffix (string-ascii 50))
  )
  (let
    (
      (pattern-id (+ u1 u0))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set file-patterns 
      { pattern-id: pattern-id }
      { 
        base-name: base-name, 
        version-suffix: version-suffix,
        match-count: u0
      }
    )
    (ok pattern-id)
  )
)

;; Mark a reference as recovered
(define-public (recover-reference 
    (reference-id uint) 
    (new-path (string-ascii 300))
  )
  (let
    (
      (ref (unwrap! (map-get? attachment-references { reference-id: reference-id }) err-reference-not-found))
      (doc (unwrap! (map-get? documents { document-id: (get document-id ref) }) err-document-not-found))
      (recovery-id (+ (var-get total-recovered) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get is-broken ref) err-invalid-status)
    
    ;; Update reference status
    (map-set attachment-references 
      { reference-id: reference-id }
      (merge ref { is-broken: false })
    )
    
    ;; Log recovery
    (map-set recovery-log 
      { recovery-id: recovery-id }
      { 
        reference-id: reference-id,
        old-path: (get referenced-path ref),
        new-path: new-path,
        recovered-at: current-block,
        recovered-by: tx-sender
      }
    )
    
    ;; Update document broken count
    (map-set documents 
      { document-id: (get document-id ref) }
      (merge doc {
        broken-count: (if (> (get broken-count doc) u0)
          (- (get broken-count doc) u1)
          u0
        )
      })
    )
    
    (var-set total-recovered recovery-id)
    (ok recovery-id)
  )
)

;; Update attachment status
(define-public (update-attachment-status 
    (attachment-id uint) 
    (new-status (string-ascii 20))
  )
  (let
    (
      (attachment (unwrap! (map-get? attachments { attachment-id: attachment-id }) err-attachment-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set attachments 
      { attachment-id: attachment-id }
      (merge attachment { status: new-status })
    )
    (ok true)
  )
)

;; Scan document for references
(define-public (scan-document (document-id uint))
  (let
    (
      (doc (unwrap! (map-get? documents { document-id: document-id }) err-document-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set documents 
      { document-id: document-id }
      (merge doc { last-scanned: current-block })
    )
    (ok true)
  )
)

;; title: markdown-attachment-archaeologist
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

