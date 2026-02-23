;; LabDAO Equipment Sharing Smart Contract
;; A decentralized system for managing shared research equipment

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-payment (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-equipment-unavailable (err u105))
(define-constant err-invalid-member (err u106))
(define-constant err-booking-conflict (err u107))
(define-constant err-invalid-time (err u108))
(define-constant err-equipment-in-use (err u109))
(define-constant err-invalid-vote (err u110))

;; Member types
(define-constant member-type-admin u1)
(define-constant member-type-research u2) 
(define-constant member-type-observer u3)

;; Equipment status
(define-constant equipment-available u1)
(define-constant equipment-in-use u2)
(define-constant equipment-maintenance u3)

;; Data Variables
(define-data-var next-equipment-id uint u1)
(define-data-var next-booking-id uint u1)
(define-data-var next-vote-id uint u1)
(define-data-var total-members uint u0)
(define-data-var dao-treasury uint u0)

;; Data Maps

;; Member management
(define-map members
    principal
    {
        member-type: uint,
        join-block: uint,
        reputation-score: uint,
        total-usage-hours: uint,
        is-active: bool
    }
)

;; Equipment registry
(define-map equipment
    uint ;; equipment-id
    {
        name: (string-ascii 50),
        description: (string-ascii 200),
        owner: principal,
        hourly-cost: uint,
        status: uint,
        total-usage-hours: uint,
        condition-rating: uint,
        location: (string-ascii 100)
    }
)

;; Equipment bookings
(define-map bookings
    uint ;; booking-id
    {
        equipment-id: uint,
        user: principal,
        start-time: uint,
        end-time: uint,
        total-cost: uint,
        is-active: bool,
        booking-block: uint
    }
)

;; Governance votes
(define-map votes
    uint ;; vote-id
    {
        proposal-title: (string-ascii 100),
        proposal-description: (string-ascii 300),
        proposer: principal,
        yes-votes: uint,
        no-votes: uint,
        voting-end-block: uint,
        is-active: bool,
        vote-type: uint ;; 1=equipment purchase, 2=policy change, 3=member removal
    }
)

;; Vote participation tracking
(define-map vote-participation
    { vote-id: uint, member: principal }
    { has-voted: bool, vote-choice: bool }
)

;; Equipment availability schedule
(define-map equipment-schedule
    { equipment-id: uint, time-slot: uint }
    { is-available: bool, booked-by: (optional principal) }
)

;; Member payment tracking
(define-map member-balances
    principal
    { balance: uint, total-spent: uint }
)

;; Read-only functions

(define-read-only (get-member (member principal))
    (map-get? members member)
)

(define-read-only (get-equipment (equipment-id uint))
    (map-get? equipment equipment-id)
)

(define-read-only (get-booking (booking-id uint))
    (map-get? bookings booking-id)
)

(define-read-only (get-vote (vote-id uint))
    (map-get? votes vote-id)
)

(define-read-only (is-member (user principal))
    (is-some (map-get? members user))
)

(define-read-only (is-admin (user principal))
    (match (map-get? members user)
        member-info (is-eq (get member-type member-info) member-type-admin)
        false
    )
)

(define-read-only (get-equipment-availability (equipment-id uint) (time-slot uint))
    (default-to 
        { is-available: true, booked-by: none }
        (map-get? equipment-schedule { equipment-id: equipment-id, time-slot: time-slot })
    )
)

(define-read-only (get-member-balance (member principal))
    (default-to
        { balance: u0, total-spent: u0 }
        (map-get? member-balances member)
    )
)

(define-read-only (get-dao-stats)
    {
        total-members: (var-get total-members),
        treasury: (var-get dao-treasury),
        next-equipment-id: (var-get next-equipment-id),
        next-booking-id: (var-get next-booking-id)
    }
)

;; Public functions

;; Member management functions
(define-public (register-member (new-member principal) (member-type uint))
    (begin
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (not (is-some (map-get? members new-member))) err-already-exists)
        (asserts! (or (is-eq member-type member-type-admin) 
                     (is-eq member-type member-type-research)
                     (is-eq member-type member-type-observer)) err-invalid-member)
        
        (map-set members new-member {
            member-type: member-type,
            join-block: stacks-block-height,
            reputation-score: u100,
            total-usage-hours: u0,
            is-active: true
        })
        
        (map-set member-balances new-member {
            balance: u0,
            total-spent: u0
        })
        
        (var-set total-members (+ (var-get total-members) u1))
        (ok true)
    )
)

(define-public (update-member-status (member principal) (is-active bool))
    (begin
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (is-some (map-get? members member)) err-not-found)
        
        (map-set members member 
            (merge (unwrap! (map-get? members member) err-not-found)
                   { is-active: is-active }
            )
        )
        (ok true)
    )
)

;; Equipment management functions
(define-public (add-equipment (name (string-ascii 50)) 
                             (description (string-ascii 200))
                             (hourly-cost uint)
                             (location (string-ascii 100)))
    (let
        ((equipment-id (var-get next-equipment-id)))
        
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (> hourly-cost u0) err-invalid-member)
        
        (map-set equipment equipment-id {
            name: name,
            description: description,
            owner: tx-sender,
            hourly-cost: hourly-cost,
            status: equipment-available,
            total-usage-hours: u0,
            condition-rating: u100,
            location: location
        })
        
        (var-set next-equipment-id (+ equipment-id u1))
        (ok equipment-id)
    )
)

(define-public (update-equipment-status (equipment-id uint) (status uint))
    (begin
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (is-some (map-get? equipment equipment-id)) err-not-found)
        
        (map-set equipment equipment-id
            (merge (unwrap! (map-get? equipment equipment-id) err-not-found)
                   { status: status }
            )
        )
        (ok true)
    )
)

;; Booking system functions
(define-public (book-equipment (equipment-id uint) (start-time uint) (end-time uint))
    (let
        (
            (booking-id (var-get next-booking-id))
            (equipment-info (unwrap! (map-get? equipment equipment-id) err-not-found))
            (member-info (unwrap! (map-get? members tx-sender) err-invalid-member))
            (duration (- end-time start-time))
            (total-cost (* duration (get hourly-cost equipment-info)))
        )
        
        (asserts! (get is-active member-info) err-unauthorized)
        (asserts! (is-eq (get status equipment-info) equipment-available) err-equipment-unavailable)
        (asserts! (> end-time start-time) err-invalid-time)
        (asserts! (is-time-slot-available equipment-id start-time end-time) err-booking-conflict)
        
        ;; Create booking
        (map-set bookings booking-id {
            equipment-id: equipment-id,
            user: tx-sender,
            start-time: start-time,
            end-time: end-time,
            total-cost: total-cost,
            is-active: true,
            booking-block: stacks-block-height
        })
        
        ;; Mark time slots as booked
        (mark-time-slots-booked equipment-id start-time end-time tx-sender)
        
        ;; Update member usage
        (map-set members tx-sender
            (merge member-info
                   { total-usage-hours: (+ (get total-usage-hours member-info) duration) }
            )
        )
        
        ;; Update equipment usage
        (map-set equipment equipment-id
            (merge equipment-info
                   { total-usage-hours: (+ (get total-usage-hours equipment-info) duration) }
            )
        )
        
        (var-set next-booking-id (+ booking-id u1))
        (ok booking-id)
    )
)

(define-public (complete-booking (booking-id uint))
    (let
        ((booking-info (unwrap! (map-get? bookings booking-id) err-not-found)))
        
        (asserts! (or (is-eq tx-sender (get user booking-info)) (is-admin tx-sender)) err-unauthorized)
        (asserts! (get is-active booking-info) err-not-found)
        
        (map-set bookings booking-id
            (merge booking-info { is-active: false })
        )
        
        ;; Add to DAO treasury
        (var-set dao-treasury (+ (var-get dao-treasury) (get total-cost booking-info)))
        
        ;; Update member balance
        (let ((member-balance (get-member-balance (get user booking-info))))
            (map-set member-balances (get user booking-info)
                (merge member-balance
                       { total-spent: (+ (get total-spent member-balance) (get total-cost booking-info)) }
                )
            )
        )
        
        (ok true)
    )
)

;; Governance functions
(define-public (create-vote (title (string-ascii 100))
                           (description (string-ascii 300))
                           (vote-type uint)
                           (voting-duration uint))
    (let
        ((vote-id (var-get next-vote-id)))
        
        (asserts! (>= (get member-type (unwrap! (map-get? members tx-sender) err-invalid-member)) member-type-research) err-unauthorized)
        (asserts! (> voting-duration u0) err-invalid-vote)
        
        (map-set votes vote-id {
            proposal-title: title,
            proposal-description: description,
            proposer: tx-sender,
            yes-votes: u0,
            no-votes: u0,
            voting-end-block: (+ stacks-block-height voting-duration),
            is-active: true,
            vote-type: vote-type
        })
        
        (var-set next-vote-id (+ vote-id u1))
        (ok vote-id)
    )
)

(define-public (cast-vote (vote-id uint) (vote-choice bool))
    (let
        (
            (vote-info (unwrap! (map-get? votes vote-id) err-not-found))
            (member-info (unwrap! (map-get? members tx-sender) err-invalid-member))
        )
        
        (asserts! (get is-active vote-info) err-invalid-vote)
        (asserts! (< stacks-block-height (get voting-end-block vote-info)) err-invalid-vote)
        (asserts! (>= (get member-type member-info) member-type-research) err-unauthorized)
        (asserts! (not (has-voted vote-id tx-sender)) err-already-exists)
        
        ;; Record vote participation
        (map-set vote-participation { vote-id: vote-id, member: tx-sender }
            { has-voted: true, vote-choice: vote-choice }
        )
        
        ;; Update vote counts
        (if vote-choice
            (map-set votes vote-id
                (merge vote-info { yes-votes: (+ (get yes-votes vote-info) u1) })
            )
            (map-set votes vote-id
                (merge vote-info { no-votes: (+ (get no-votes vote-info) u1) })
            )
        )
        
        (ok true)
    )
)

(define-public (finalize-vote (vote-id uint))
    (let
        ((vote-info (unwrap! (map-get? votes vote-id) err-not-found)))
        
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (get is-active vote-info) err-invalid-vote)
        (asserts! (>= stacks-block-height (get voting-end-block vote-info)) err-invalid-time)
        
        (map-set votes vote-id
            (merge vote-info { is-active: false })
        )
        
        (ok (> (get yes-votes vote-info) (get no-votes vote-info)))
    )
)

;; Helper functions
(define-private (is-time-slot-available (equipment-id uint) (start-time uint) (end-time uint))
    (let
        ((result (fold check-time-slot-helper
                      (list start-time (+ start-time u1) (+ start-time u2) (+ start-time u3) (+ start-time u4))
                      { available: true, equipment-id: equipment-id, end-time: end-time }
                  )))
        (get available result)
    )
)

(define-private (check-time-slot-helper (time-slot uint) (acc { available: bool, equipment-id: uint, end-time: uint }))
    (if (and (get available acc) (< time-slot (get end-time acc)))
        (let
            ((slot-info (get-equipment-availability (get equipment-id acc) time-slot)))
            (merge acc { available: (get is-available slot-info) })
        )
        acc
    )
)

(define-private (mark-time-slots-booked (equipment-id uint) (start-time uint) (end-time uint) (user principal))
    (begin
        (fold mark-slot-helper
              (list start-time (+ start-time u1) (+ start-time u2) (+ start-time u3) (+ start-time u4))
              { equipment-id: equipment-id, end-time: end-time, user: user }
        )
        true
    )
)

(define-private (mark-slot-helper (time-slot uint) (acc { equipment-id: uint, end-time: uint, user: principal }))
    (if (< time-slot (get end-time acc))
        (begin
            (map-set equipment-schedule
                { equipment-id: (get equipment-id acc), time-slot: time-slot }
                { is-available: false, booked-by: (some (get user acc)) }
            )
            acc
        )
        acc
    )
)

(define-private (has-voted (vote-id uint) (member principal))
    (match (map-get? vote-participation { vote-id: vote-id, member: member })
        participation (get has-voted participation)
        false
    )
)

;; Initialize contract with deployer as admin
(map-set members contract-owner {
    member-type: member-type-admin,
    join-block: stacks-block-height,
    reputation-score: u100,
    total-usage-hours: u0,
    is-active: true
})

(var-set total-members u1)

