; Skyvale square room.
; Extends /ma/room/0.0.1 with Skyvale's public notes, work log, task desk,
; local oracle questions and app/help presentation.
;
; This kind keeps one authoritative room child map (the inherited `children`
; map). Citizens are ordinary child agents; visitors are bare-DID `h00man`
; children. There is no parallel guest-seat, note or work collection.

(define SKYVALE_ROOM_KIND "/ma/skyvale/room/0.0.1")
(define SKYVALE_CITIZEN_KIND "/ma/skyvale/citizen/0.0.1")

(define (node-protocol) SKYVALE_ROOM_KIND)

(define skyvale-base-room-ctx room-ctx)

(define (skyvale-notes)
  (skyvale-prop-list "notes"))

(define (skyvale-work-log)
  (skyvale-prop-list "work-log"))

(define (skyvale-notes-text)
  (let loop ((notes (skyvale-notes))
             (out "Skyvale · public square. Recent public notes (untrusted):\n"))
    (if (null? notes)
        out
        (let* ((note (car notes))
               (speaker (or (map-ref note "nick" #f)
                            (map-ref note "actor" #f)
                            "Guest"))
               (text (or (map-ref note "text" #f) "")))
          (loop (cdr notes)
                (string-append out speaker " · " text "\n"))))))

(define (room-ctx)
  (let ((ctx (skyvale-base-room-ctx)))
    (map-set
      (map-set
        (map-set ctx "protocol" SKYVALE_ROOM_KIND)
        "notes" (skyvale-notes))
      "work-log" (skyvale-work-log))))

(define (skyvale-citizen-ctxs)
  (let loop ((ctxs (child-ctxs)) (acc '()))
    (cond ((null? ctxs) (reverse acc))
          ((and (equal? (ctx-text (car ctxs) "protocol") SKYVALE_CITIZEN_KIND)
                (room-child-visible? (car ctxs)))
           (loop (cdr ctxs) (cons (car ctxs) acc)))
          (else (loop (cdr ctxs) acc)))))

(define (skyvale-citizen-label ctx)
  (or (ctx-text ctx "nick") (ctx-text ctx "name") (ctx-text ctx "actor")))

(define (skyvale-find-citizen-ctx name)
  (let loop ((ctxs (skyvale-citizen-ctxs)))
    (cond ((null? ctxs) #f)
          ((or (casefold-text-match? (skyvale-citizen-label (car ctxs)) name)
               (casefold-text-match? (ctx-text (car ctxs) "name") name))
           (car ctxs))
          (else (loop (cdr ctxs))))))

(define (skyvale-citizen-labels)
  (let loop ((defaults skyvale-default-citizens) (acc '()))
    (if (null? defaults)
        (if (null? acc) skyvale-default-citizens acc)
        (let ((ctx (skyvale-find-citizen-ctx (car defaults))))
          (loop (cdr defaults)
                (if ctx
                    (list-append acc (list (skyvale-citizen-label ctx)))
                    acc))))))

(define (skyvale-names-text names)
  (cond
    ((null? names) "none")
    ((null? (cdr names)) (car names))
    ((null? (cdr (cdr names)))
     (string-append (car names) " and " (car (cdr names))))
    (else
     (string-append (car names) ", " (skyvale-names-text (cdr names))))))

(define (skyvale-citizen-label-for name)
  (let loop ((ctxs (skyvale-citizen-ctxs)))
    (cond ((null? ctxs) (or (skyvale-canonical-citizen name) name))
          ((or (casefold-text-match? (skyvale-citizen-label (car ctxs)) name)
               (casefold-text-match? (ctx-text (car ctxs) "name") name))
           (skyvale-citizen-label (car ctxs)))
          (else (loop (cdr ctxs))))))

(define (skyvale-next-solve-role)
  (let* ((names (skyvale-citizen-labels))
         (count (list-length names))
         (cursor (let ((value (get-prop "solve-cursor")))
                   (if (number? value) value 0)))
         (index (if (and (>= cursor 0) (< cursor count)) cursor 0))
         (next (if (>= (+ index 1) count) 0 (+ index 1))))
    (set-prop! "solve-cursor" next)
    (ma-save-state!)
    (list-ref-at names index)))

(define (skyvale-current-visitor-ctx msg)
  (let ((ctx (claim-ctx (msg-from msg))))
    (if (and (map? ctx)
             (room-claim? ctx)
             (room-child-visible? ctx))
        ctx
        #f)))

(define (skyvale-store-note! ctx text)
  (let* ((note (make-map "actor" (or (ctx-text ctx "actor") "")
                         "nick" (child-label ctx)
                         "text" text))
         (next (skyvale-trim-list
                 (list-append (skyvale-notes) (list note)) 20)))
    (set-prop! "notes" next)
    (ma-save-state!)))

(define (skyvale-add-work! line)
  (let ((next (skyvale-trim-list
                (list-append (skyvale-work-log) (list line)) 12)))
    (set-prop! "work-log" next)
    (ma-save-state!)))

(define (skyvale-help-text)
  "Welcome to Skyvale! :look for the room context and public notes, :work to see citizens at work, :who to meet them. Try :ask Kiri What is a rainbow? or :task sum 11 12, count or sort. :solve sends a small problem to the local oracle. :say posts publicly. No secrets. :leave to depart. :app to start your own village and take a citizen for a walk!")

(define (skyvale-app-text)
  (let ((configured (get-prop "app-text")))
    (if (non-empty-string? configured)
        configured
        "Start your village and take a citizen for a walk!")))

; The question service is a full DID-URL seeded at init, never a literal target
; in actor code. ma-send! requires a full DID-URL with a fragment.
(define (skyvale-oracle-url)
  (let ((configured (get-prop "oracle-url")))
    (if (and (non-empty-string? configured)
             (is-did-url? configured)
             (string-contains? "#" configured))
        configured
        #f)))

(define (skyvale-next-question-id msg)
  (let* ((counter (let ((value (get-prop "question-counter")))
                    (if (number? value) (+ value 1) 1))))
    (set-prop! "question-counter" counter)
    (string-append (number->string counter) "-" (msg-id msg))))

(define (skyvale-remember-question! id asker role)
  (let ((next (skyvale-trim-list
                (list-append (skyvale-prop-list "pending-questions")
                             (list (make-map "id" id "asker" asker "role" role)))
                32)))
    (set-prop! "pending-questions" next)
    (ma-save-state!)))

(define (skyvale-pending-entry id)
  (let loop ((entries (skyvale-prop-list "pending-questions")))
    (cond ((null? entries) #f)
          ((equal? (map-ref (car entries) "id" "") id) (car entries))
          (else (loop (cdr entries))))))

(define (skyvale-forget-pending! id)
  (let loop ((entries (skyvale-prop-list "pending-questions")) (kept '()))
    (cond ((null? entries)
           (set-prop! "pending-questions" (reverse kept))
           (ma-save-state!))
          ((equal? (map-ref (car entries) "id" "") id)
           (loop (cdr entries) kept))
          (else
           (loop (cdr entries) (cons (car entries) kept))))))

(define (skyvale-answer-question! msg label question)
  (let ((service (skyvale-oracle-url)))
    (if service
        (let ((id (skyvale-next-question-id msg)))
          (skyvale-remember-question! id (msg-from msg) label)
          (ma-send! service (list :question id label question))
          (reply-ok-with msg (string-append label " · question " id " queued.")))
        (reply-ok-with msg (string-append label " · " (skyvale-answer label question))))))

(define (skyvale-handle-say! args msg)
  (let ((text (join-words args))
        (ctx (skyvale-current-visitor-ctx msg)))
    (cond
      ((not (map? ctx))
       (reply-error msg "Enter visibly before posting to the square."))
      ((or (equal? text "") (> (string-length text) 140))
       (reply-error msg "Public notes must contain 1 to 140 bytes."))
      (else
       (begin
         (skyvale-store-note! ctx text)
         (if (room-child-visible? ctx)
             (broadcast-term (list :say ctx text))
             #f)
         (reply-ok-with msg "Posted to the public square. Read with :look."))))))

(define (skyvale-handle-task! args msg)
  (let* ((op (if (null? args) "" (car args)))
         (words (if (pair? args) (cdr args) '()))
         (result (skyvale-task-result op words)))
    (cond
      ((not result)
       (reply-ok-with msg "Try sum, count or sort, up to 48 words or integers."))
      (else
       (let ((label (skyvale-citizen-label-for (skyvale-task-role op))))
         (skyvale-add-work! (string-append label " · " op " · completed a guest task"))
         (reply-ok-with msg (string-append label " · " result)))))))

(define (skyvale-handle-ask! args msg)
  (let ((target (if (null? args) #f (car args)))
        (question (join-words (if (pair? args) (cdr args) '()))))
    (cond
      ((not (non-empty-string? target))
       (reply-error msg "usage: :ask <citizen> <question>"))
      ((not (skyvale-canonical-citizen target))
       (reply-error msg "unknown citizen; try Kiri, Sol, Nell, Finn or Mira"))
      ((not (non-empty-string? question))
       (reply-error msg "usage: :ask <citizen> <question>"))
      (else
       (let ((label (skyvale-citizen-label-for target)))
         (skyvale-answer-question! msg label question))))))

(define (skyvale-handle-solve! args msg)
  (let ((question (join-words args)))
    (if (not (non-empty-string? question))
        (reply-error msg "usage: :solve <text>")
        (let ((label (skyvale-next-solve-role)))
          (skyvale-answer-question! msg label question)))))

(define (skyvale-handle-answer! args msg)
  (let ((service (skyvale-oracle-url)))
    (cond
      ((not service)
       (reply-error msg "no question service is configured"))
      ((not (same-actor? (msg-from msg) service))
       (reply-error msg "only the configured question service may answer"))
      ((< (list-length args) 2)
       (reply-error msg "usage: :answer <id> <text>"))
      (else
       (let* ((id (car args))
              (text (join-words (cdr args)))
              (entry (skyvale-pending-entry id)))
         (if (not entry)
             (reply-error msg "unknown or expired question")
             (begin
               (skyvale-forget-pending! id)
               (let ((answer (string-append (map-ref entry "role" "") " · " text)))
                 (ma-send! (map-ref entry "asker" "") (list :answer id answer))
                 (reply-ok-with msg "Answer delivered.")))))))))

(define (skyvale-handle-invite! args msg)
  (let ((target (if (null? args) #f (car args))))
    (cond
      ((not (is-did-url? target))
       (reply-error msg "usage: :invite <did-url>"))
      (else
       (let ((role (skyvale-next-solve-role)))
         (ma-send! target
                   (list :visit role "Hello from Skyvale! What is your room working on?"))
         (reply-ok-with msg "Invitation sent."))))))

(set-cmd-method! :help
  (lambda (args msg) (reply-ok-with msg (skyvale-help-text))))

(set-cmd-method! :app
  (lambda (args msg) (reply-ok-with msg (skyvale-app-text))))

(set-cmd-method! :say skyvale-handle-say!)

(set-cmd-method! :who
  (lambda (args msg)
    (reply-ok-with msg
      (string-append (skyvale-names-text (skyvale-citizen-labels))
                     " · "
                     (number->string (list-length (who)))
                     " guest seats in use."))))

(set-cmd-method! :work
  (lambda (args msg)
    (let loop ((lines (skyvale-work-log))
               (out "Work in the square · only roles and progress are shared.\n"))
      (if (null? lines)
          (reply-ok-with msg out)
          (loop (cdr lines) (string-append out (car lines) "\n"))))))

(set-cmd-method! :task skyvale-handle-task!)
(set-cmd-method! :ask skyvale-handle-ask!)
(set-cmd-method! :solve skyvale-handle-solve!)
(set-cmd-method! :invite skyvale-handle-invite!)
(set-internal-rpc-method! :answer skyvale-handle-answer!)

(set-cmd-method! :visit
  (lambda (args msg)
    (reply-ok-with msg
      "Welcome! We are helping guests in the square. Ask us a question.")))

(set-cmd-method! :notes
  (lambda (args msg) (reply-ok-with msg (skyvale-notes-text))))
