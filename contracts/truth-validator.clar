;; Truth Validator Contract for Decentralized News Verification
;; Manages article submissions, community fact-checking, and journalist reputation

;; Define constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u3001))
(define-constant ERR_ARTICLE_NOT_FOUND (err u3002))
(define-constant ERR_INSUFFICIENT_STAKE (err u3003))
(define-constant ERR_ALREADY_REVIEWED (err u3004))
(define-constant ERR_INVALID_RATING (err u3005))
(define-constant ERR_VERIFICATION_COMPLETE (err u3006))
(define-constant ERR_JOURNALIST_NOT_FOUND (err u3007))
(define-constant ERR_REVIEWER_NOT_QUALIFIED (err u3008))
(define-constant ERR_APPEAL_WINDOW_CLOSED (err u3009))
(define-constant ERR_INSUFFICIENT_CONSENSUS (err u3010))
(define-constant ERR_PENALTY_ALREADY_APPLIED (err u3011))
(define-constant ERR_INVALID_TIMEFRAME (err u3012))

;; Define data variables
(define-data-var next-article-id uint u1)
(define-data-var minimum-reviewer-stake uint u1000000) ;; 1 token
(define-data-var verification-reward uint u100000) ;; 0.1 tokens
(define-data-var misinformation-penalty uint u5000000) ;; 5 tokens
(define-data-var consensus-threshold uint u3) ;; Minimum reviewers needed
(define-data-var total-articles uint u0)
(define-data-var total-verified uint u0)
(define-data-var total-misinformation uint u0)

;; Article status constants
(define-constant STATUS_SUBMITTED u1)
(define-constant STATUS_UNDER_REVIEW u2)
(define-constant STATUS_VERIFIED u3)
(define-constant STATUS_DISPUTED u4)
(define-constant STATUS_FLAGGED_MISINFORMATION u5)

;; Rating constants
(define-constant RATING_VERIFIED u1)
(define-constant RATING_QUESTIONABLE u2)
(define-constant RATING_MISINFORMATION u3)

;; Articles registry
(define-map articles
  uint ;; article-id
  {
    author: principal,
    title: (string-ascii 200),
    content-hash: (string-ascii 64), ;; IPFS hash
    sources: (list 10 (string-ascii 200)),
    category: (string-ascii 50),
    submitted-at: uint,
    status: uint,
    final-rating: uint,
    total-reviews: uint,
    consensus-rating: uint,
    reward-distributed: bool
  }
)

;; Journalist profiles
(define-map journalists
  principal
  {
    name: (string-ascii 100),
    reputation-score: uint,
    articles-submitted: uint,
    articles-verified: uint,
    articles-disputed: uint,
    total-earnings: uint,
    penalties-paid: uint,
    registration-date: uint,
    active: bool
  }
)

;; Fact-checker profiles
(define-map reviewers
  principal
  {
    name: (string-ascii 100),
    reputation-score: uint,
    reviews-completed: uint,
    accuracy-rate: uint,
    stake-amount: uint,
    total-earnings: uint,
    registration-date: uint,
    qualified: bool
  }
)

;; Article reviews
(define-map article-reviews
  { article-id: uint, reviewer: principal }
  {
    rating: uint,
    confidence-level: uint,
    justification: (string-ascii 500),
    sources-checked: uint,
    submitted-at: uint,
    stake-amount: uint,
    reward-earned: uint
  }
)

;; Review consensus tracking
(define-map review-consensus
  uint ;; article-id
  {
    verified-votes: uint,
    questionable-votes: uint,
    misinformation-votes: uint,
    total-stake: uint,
    consensus-reached: bool,
    final-decision: uint
  }
)

;; Penalty records
(define-map penalty-records
  { journalist: principal, article-id: uint }
  {
    penalty-amount: uint,
    reason: (string-ascii 200),
    applied-at: uint,
    appealed: bool,
    appeal-successful: bool
  }
)

;; Reward distribution history
(define-map reward-distributions
  { article-id: uint, recipient: principal }
  {
    reward-type: (string-ascii 50),
    amount: uint,
    distributed-at: uint
  }
)

;; Appeal cases
(define-map appeal-cases
  { article-id: uint, appellant: principal }
  {
    appeal-reason: (string-ascii 500),
    submitted-at: uint,
    resolved: bool,
    decision: uint,
    resolved-at: uint
  }
)

;; === PUBLIC FUNCTIONS ===

;; Register as journalist
(define-public (register-journalist (name (string-ascii 100)))
  (let
    (
      (existing-journalist (map-get? journalists tx-sender))
    )
    (asserts! (is-none existing-journalist) ERR_NOT_AUTHORIZED)
    
    (map-set journalists tx-sender
      {
        name: name,
        reputation-score: u100,
        articles-submitted: u0,
        articles-verified: u0,
        articles-disputed: u0,
        total-earnings: u0,
        penalties-paid: u0,
        registration-date: block-height,
        active: true
      }
    )
    
    (ok true)
  )
)

;; Register as fact-checker
(define-public (register-reviewer (name (string-ascii 100)) (stake-amount uint))
  (let
    (
      (existing-reviewer (map-get? reviewers tx-sender))
    )
    (asserts! (is-none existing-reviewer) ERR_NOT_AUTHORIZED)
    (asserts! (>= stake-amount (var-get minimum-reviewer-stake)) ERR_INSUFFICIENT_STAKE)
    
    ;; Transfer stake to contract
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    
    (map-set reviewers tx-sender
      {
        name: name,
        reputation-score: u100,
        reviews-completed: u0,
        accuracy-rate: u100,
        stake-amount: stake-amount,
        total-earnings: u0,
        registration-date: block-height,
        qualified: true
      }
    )
    
    (ok true)
  )
)

;; Submit article for verification
(define-public (submit-article (title (string-ascii 200)) (content-hash (string-ascii 64)) (sources (list 10 (string-ascii 200))) (category (string-ascii 50)))
  (let
    (
      (article-id (var-get next-article-id))
      (journalist-data (unwrap! (map-get? journalists tx-sender) ERR_JOURNALIST_NOT_FOUND))
    )
    (asserts! (get active journalist-data) ERR_NOT_AUTHORIZED)
    
    ;; Create article entry
    (map-set articles article-id
      {
        author: tx-sender,
        title: title,
        content-hash: content-hash,
        sources: sources,
        category: category,
        submitted-at: block-height,
        status: STATUS_SUBMITTED,
        final-rating: u0,
        total-reviews: u0,
        consensus-rating: u0,
        reward-distributed: false
      }
    )
    
    ;; Initialize consensus tracking
    (map-set review-consensus article-id
      {
        verified-votes: u0,
        questionable-votes: u0,
        misinformation-votes: u0,
        total-stake: u0,
        consensus-reached: false,
        final-decision: u0
      }
    )
    
    ;; Update journalist stats
    (map-set journalists tx-sender
      (merge journalist-data {
        articles-submitted: (+ (get articles-submitted journalist-data) u1)
      })
    )
    
    ;; Update counters
    (var-set next-article-id (+ article-id u1))
    (var-set total-articles (+ (var-get total-articles) u1))
    
    (ok article-id)
  )
)

;; Submit article review
(define-public (submit-review (article-id uint) (rating uint) (confidence-level uint) (justification (string-ascii 500)) (sources-checked uint))
  (let
    (
      (article-data (unwrap! (map-get? articles article-id) ERR_ARTICLE_NOT_FOUND))
      (reviewer-data (unwrap! (map-get? reviewers tx-sender) ERR_REVIEWER_NOT_QUALIFIED))
      (existing-review (map-get? article-reviews { article-id: article-id, reviewer: tx-sender }))
      (review-stake (/ (get stake-amount reviewer-data) u10)) ;; 10% of total stake
    )
    (asserts! (get qualified reviewer-data) ERR_REVIEWER_NOT_QUALIFIED)
    (asserts! (is-none existing-review) ERR_ALREADY_REVIEWED)
    (asserts! (and (>= rating u1) (<= rating u3)) ERR_INVALID_RATING)
    (asserts! (and (>= confidence-level u1) (<= confidence-level u100)) ERR_INVALID_RATING)
    (asserts! (not (is-eq (get status article-data) STATUS_VERIFIED)) ERR_VERIFICATION_COMPLETE)
    
    ;; Submit review
    (map-set article-reviews { article-id: article-id, reviewer: tx-sender }
      {
        rating: rating,
        confidence-level: confidence-level,
        justification: justification,
        sources-checked: sources-checked,
        submitted-at: block-height,
        stake-amount: review-stake,
        reward-earned: u0
      }
    )
    
    ;; Update article status
    (map-set articles article-id
      (merge article-data {
        status: STATUS_UNDER_REVIEW,
        total-reviews: (+ (get total-reviews article-data) u1)
      })
    )
    
    ;; Update consensus tracking
    (let
      (
        (consensus-data (unwrap! (map-get? review-consensus article-id) ERR_ARTICLE_NOT_FOUND))
      )
      (map-set review-consensus article-id
        (merge consensus-data {
          verified-votes: (if (is-eq rating RATING_VERIFIED) 
                            (+ (get verified-votes consensus-data) u1) 
                            (get verified-votes consensus-data)),
          questionable-votes: (if (is-eq rating RATING_QUESTIONABLE) 
                                (+ (get questionable-votes consensus-data) u1) 
                                (get questionable-votes consensus-data)),
          misinformation-votes: (if (is-eq rating RATING_MISINFORMATION) 
                                  (+ (get misinformation-votes consensus-data) u1) 
                                  (get misinformation-votes consensus-data)),
          total-stake: (+ (get total-stake consensus-data) review-stake)
        })
      )
    )
    
    ;; Update reviewer stats
    (map-set reviewers tx-sender
      (merge reviewer-data {
        reviews-completed: (+ (get reviews-completed reviewer-data) u1)
      })
    )
    
    ;; Check for consensus
    (try! (check-consensus article-id))
    
    (ok true)
  )
)

;; Finalize article verification based on consensus
(define-private (check-consensus (article-id uint))
  (let
    (
      (article-data (unwrap! (map-get? articles article-id) ERR_ARTICLE_NOT_FOUND))
      (consensus-data (unwrap! (map-get? review-consensus article-id) ERR_ARTICLE_NOT_FOUND))
      (threshold (var-get consensus-threshold))
    )
    (if (>= (get total-reviews article-data) threshold)
      (let
        (
          (verified-votes (get verified-votes consensus-data))
          (questionable-votes (get questionable-votes consensus-data))
          (misinformation-votes (get misinformation-votes consensus-data))
          (final-decision (if (>= verified-votes (if (>= questionable-votes misinformation-votes) questionable-votes misinformation-votes))
                            RATING_VERIFIED
                            (if (>= questionable-votes misinformation-votes)
                              RATING_QUESTIONABLE
                              RATING_MISINFORMATION)))
          (final-status (if (is-eq final-decision RATING_VERIFIED)
                          STATUS_VERIFIED
                          (if (is-eq final-decision RATING_QUESTIONABLE)
                            STATUS_DISPUTED
                            STATUS_FLAGGED_MISINFORMATION)))
        )
        
        ;; Update article with final decision
        (map-set articles article-id
          (merge article-data {
            status: final-status,
            final-rating: final-decision,
            consensus-rating: final-decision
          })
        )
        
        ;; Update consensus tracking
        (map-set review-consensus article-id
          (merge consensus-data {
            consensus-reached: true,
            final-decision: final-decision
          })
        )
        
        ;; Distribute rewards or penalties
        (if (is-eq final-decision RATING_VERIFIED)
          (begin
            (try! (distribute-verification-rewards article-id))
            (var-set total-verified (+ (var-get total-verified) u1))
          )
          (if (is-eq final-decision RATING_MISINFORMATION)
            (begin
              (try! (apply-misinformation-penalty article-id))
              (var-set total-misinformation (+ (var-get total-misinformation) u1))
            )
            true
          )
        )
        
        (ok true)
      )
      (ok false) ;; Not enough reviews yet
    )
  )
)

;; Distribute rewards for verified articles
(define-private (distribute-verification-rewards (article-id uint))
  (let
    (
      (article-data (unwrap! (map-get? articles article-id) ERR_ARTICLE_NOT_FOUND))
      (reward-amount (var-get verification-reward))
    )
    ;; Reward journalist
    (try! (as-contract (stx-transfer? reward-amount tx-sender (get author article-data))))
    
    ;; Record reward distribution
    (map-set reward-distributions { article-id: article-id, recipient: (get author article-data) }
      {
        reward-type: "verification-reward",
        amount: reward-amount,
        distributed-at: block-height
      }
    )
    
    ;; Update journalist earnings
    (let
      (
        (journalist-data (unwrap! (map-get? journalists (get author article-data)) ERR_JOURNALIST_NOT_FOUND))
      )
      (map-set journalists (get author article-data)
        (merge journalist-data {
          articles-verified: (+ (get articles-verified journalist-data) u1),
          total-earnings: (+ (get total-earnings journalist-data) reward-amount),
          reputation-score: (if (< (+ (get reputation-score journalist-data) u10) u1000)
                              (+ (get reputation-score journalist-data) u10)
                              u1000)
        })
      )
    )
    
    ;; Mark reward as distributed
    (map-set articles article-id
      (merge article-data { reward-distributed: true })
    )
    
    (ok true)
  )
)

;; Apply penalty for misinformation
(define-private (apply-misinformation-penalty (article-id uint))
  (let
    (
      (article-data (unwrap! (map-get? articles article-id) ERR_ARTICLE_NOT_FOUND))
      (penalty-amount (var-get misinformation-penalty))
      (journalist (get author article-data))
    )
    ;; Transfer penalty from journalist
    (try! (stx-transfer? penalty-amount journalist (as-contract tx-sender)))
    
    ;; Record penalty
    (map-set penalty-records { journalist: journalist, article-id: article-id }
      {
        penalty-amount: penalty-amount,
        reason: "Misinformation content",
        applied-at: block-height,
        appealed: false,
        appeal-successful: false
      }
    )
    
    ;; Update journalist stats
    (let
      (
        (journalist-data (unwrap! (map-get? journalists journalist) ERR_JOURNALIST_NOT_FOUND))
      )
      (map-set journalists journalist
        (merge journalist-data {
          articles-disputed: (+ (get articles-disputed journalist-data) u1),
          penalties-paid: (+ (get penalties-paid journalist-data) penalty-amount),
          reputation-score: (if (> (get reputation-score journalist-data) u50)
                              (- (get reputation-score journalist-data) u50)
                              u1)
        })
      )
    )
    
    (ok true)
  )
)

;; Appeal misinformation penalty
(define-public (submit-appeal (article-id uint) (appeal-reason (string-ascii 500)))
  (let
    (
      (article-data (unwrap! (map-get? articles article-id) ERR_ARTICLE_NOT_FOUND))
      (penalty-data (map-get? penalty-records { journalist: tx-sender, article-id: article-id }))
    )
    (asserts! (is-eq tx-sender (get author article-data)) ERR_NOT_AUTHORIZED)
    (asserts! (is-some penalty-data) ERR_NOT_AUTHORIZED)
    (asserts! (< (- block-height (get submitted-at article-data)) u4320) ERR_APPEAL_WINDOW_CLOSED) ;; 30 days
    
    (map-set appeal-cases { article-id: article-id, appellant: tx-sender }
      {
        appeal-reason: appeal-reason,
        submitted-at: block-height,
        resolved: false,
        decision: u0,
        resolved-at: u0
      }
    )
    
    (ok true)
  )
)

;; === READ-ONLY FUNCTIONS ===

(define-read-only (get-article-info (article-id uint))
  (map-get? articles article-id)
)

(define-read-only (get-journalist-profile (journalist principal))
  (map-get? journalists journalist)
)

(define-read-only (get-reviewer-profile (reviewer principal))
  (map-get? reviewers reviewer)
)

(define-read-only (get-article-review (article-id uint) (reviewer principal))
  (map-get? article-reviews { article-id: article-id, reviewer: reviewer })
)

(define-read-only (get-consensus-status (article-id uint))
  (map-get? review-consensus article-id)
)

(define-read-only (get-platform-stats)
  {
    total-articles: (var-get total-articles),
    total-verified: (var-get total-verified),
    total-misinformation: (var-get total-misinformation),
    verification-reward: (var-get verification-reward),
    misinformation-penalty: (var-get misinformation-penalty)
  }
)

(define-read-only (get-penalty-record (journalist principal) (article-id uint))
  (map-get? penalty-records { journalist: journalist, article-id: article-id })
)

(define-read-only (get-appeal-case (article-id uint) (appellant principal))
  (map-get? appeal-cases { article-id: article-id, appellant: appellant })
)

;; === ADMIN FUNCTIONS ===

(define-public (update-platform-parameters (min-stake uint) (reward uint) (penalty uint) (threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set minimum-reviewer-stake min-stake)
    (var-set verification-reward reward)
    (var-set misinformation-penalty penalty)
    (var-set consensus-threshold threshold)
    (ok true)
  )
)

(define-public (resolve-appeal (article-id uint) (appellant principal) (decision uint))
  (let
    (
      (appeal-data (unwrap! (map-get? appeal-cases { article-id: article-id, appellant: appellant }) ERR_ARTICLE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (not (get resolved appeal-data)) ERR_NOT_AUTHORIZED)
    
    (map-set appeal-cases { article-id: article-id, appellant: appellant }
      (merge appeal-data {
        resolved: true,
        decision: decision,
        resolved-at: block-height
      })
    )
    
    (ok true)
  )
)


;; title: truth-validator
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

