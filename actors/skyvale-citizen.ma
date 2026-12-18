; Skyvale citizen agent.
; Extends /ma/scheme/agent/0.0.1. Each citizen is an ordinary child agent of
; the Skyvale room with its own role and direct :ask/:task verbs.

(define SKYVALE_CITIZEN_KIND "/ma/skyvale/citizen/0.0.1")

(define (node-protocol) SKYVALE_CITIZEN_KIND)

(define (skyvale-citizen-role)
  (let ((role (get-prop "role")))
    (if (non-empty-string? role) role (nick))))

(define (agent-help-extra)
  (string-append
    "  :ask <question>  ask " (nick) " a question\n"
    "  :task <sum|count|sort> <words...>  run a citizen task\n"))

(set-rpc-method! :role?
  (lambda (args msg)
    (if (null? args)
        (reply-ok-with msg (skyvale-citizen-role))
        (reply-error msg "usage: :role?"))))

(set-cmd-method! :ask
  (lambda (args msg)
    (if (null? args)
        (reply-error msg "usage: :ask <question>")
        (reply-ok-with msg
          (string-append (nick) " · "
                         (skyvale-answer (skyvale-citizen-role) (join-words args)))))))

(set-cmd-method! :task
  (lambda (args msg)
    (let* ((op (if (null? args) "" (car args)))
           (words (if (pair? args) (cdr args) '()))
           (result (skyvale-task-result op words)))
      (cond
        ((not result)
         (reply-ok-with msg "Try sum, count or sort, up to 48 words or integers."))
        (else
         (set-prop! "last-task" (string-append op " · " result))
         (ma-save-state!)
         (reply-ok-with msg (string-append (nick) " · " result)))))))

; ── Room say listener and AI upstream ─────────────────────────────────────
; Citizens hear the room's [:event, :say, ctx, text] broadcasts. A citizen
; addressed at the start of a guest's say forwards that text to its
; configured upstream gateway and speaks the reply back into the room it is
; in. The upstream is assumed to answer with a plain text string; errors are
; spoken in the room so they are visible while the integration is new.

(define (skyvale-citizen-upstream)
  (let ((configured (get-prop "upstream-url")))
    (cond ((not (non-empty-string? configured)) #f)
          ((not (is-did-url? configured)) #f)
          ((not (string-contains? "#" configured)) #f)
          (else configured))))

(define (skyvale-citizen-addressed? text)
  (or (skyvale-text-addressed? text (skyvale-citizen-role))
      (skyvale-text-addressed? text (nick))
      (skyvale-text-addressed? text (name))))

(define (skyvale-citizen-valid-room ref)
  (and (non-empty-string? ref)
       (is-did-url? ref)
       (string-contains? "#" ref)))

(define (skyvale-citizen-room)
  (let ((here (node-here))
        (parent (node-parent))
        (remembered (get-prop "skyvale-room")))
    (cond ((skyvale-citizen-valid-room here) here)
          ((skyvale-citizen-valid-room parent) parent)
          ((skyvale-citizen-valid-room remembered) remembered)
          (else #f))))

(define (skyvale-citizen-remember-room! room)
  (if (and (skyvale-citizen-valid-room room)
           (not (equal? (get-prop "skyvale-room") room)))
      (begin
        (set-prop! "skyvale-room" room)
        (ma-save-state!))
      #f))

(define (skyvale-citizen-event-room-ok? room)
  (let ((known (skyvale-citizen-room)))
    (or (not known)
        (same-actor? room known))))

(define (skyvale-citizen-say! text)
  (let ((room (skyvale-citizen-room)))
    (if (and room (non-empty-string? text))
        (begin
          (ma-send! room (list :say text))
          #t)
        #f)))

(define (skyvale-citizen-forward! text)
  (let ((upstream (skyvale-citizen-upstream)))
    (cond
      ((not upstream)
       (skyvale-citizen-say! "upstream is not configured (set upstream-url)")
       #f)
      ((not (non-empty-string? text)) #f)
      (else
       ; The deployed gateway takes [:ask, <recipient>, <question>].
       ; A plain-text personal upstream changes only this send.
       (ma-send! upstream (list :ask (skyvale-citizen-role) text))
       #t))))

(define (node-on-event event args msg)
  (let ((room (msg-from msg)))
    (cond
      ((not (equal? event :say)) #f)
      ((not (skyvale-citizen-valid-room room)) #f)
      ((not (skyvale-citizen-event-room-ok? room)) #f)
      (else
       (begin
         (skyvale-citizen-remember-room! room)
         (let ((speaker (arg-at-or-false args 0))
               (text (arg-at-or-false args 1)))
           (cond
             ((not (string? text)) #f)
             ((equal? (ctx-text speaker "protocol") SKYVALE_CITIZEN_KIND) #f)
             ((same-actor? (ctx-text speaker "actor") (self)) #f)
             ((not (skyvale-citizen-addressed? text)) #f)
             (else (skyvale-citizen-forward! text)))))))))

(define (skyvale-citizen-last-text args)
  (cond ((null? args) #f)
        ((null? (cdr args)) (if (string? (car args)) (car args) #f))
        (else (skyvale-citizen-last-text (cdr args)))))

(define (skyvale-citizen-clean-answer raw)
  (let* ((trimmed (string-trim raw))
         (role-prefix (string-append (skyvale-citizen-role) " · "))
         (nick-prefix (string-append (nick) " · "))
         (stripped (skyvale-strip-prefix
                     role-prefix
                     (skyvale-strip-prefix nick-prefix trimmed))))
    (if (non-empty-string? stripped) stripped #f)))

(define (skyvale-citizen-say-answer! raw)
  (let ((text (skyvale-citizen-clean-answer raw)))
    (if text
        (skyvale-citizen-say! text)
        (skyvale-citizen-say! "upstream returned an empty answer"))))

(define (skyvale-citizen-on-upstream-answer args msg)
  (let ((upstream (skyvale-citizen-upstream)))
    (if (and upstream
             (same-actor? (msg-from msg) upstream))
        (let ((text (skyvale-citizen-last-text args)))
          (if text
              (skyvale-citizen-say-answer! text)
              (skyvale-citizen-say! "upstream returned an empty answer")))
        #f)))

(define (skyvale-citizen-on-upstream-error args msg)
  (let ((upstream (skyvale-citizen-upstream)))
    (if (and upstream
             (same-actor? (msg-from msg) upstream))
        (let ((reason (skyvale-citizen-last-text args)))
          (skyvale-citizen-say!
            (string-append "upstream error: "
                           (if reason reason "unknown"))))
        #f)))

; A bare text term has no leading verb: dispatch-method! calls the default
; method with the string as `verb` and no args.
(define (skyvale-citizen-on-default verb args msg)
  (let ((upstream (skyvale-citizen-upstream)))
    (if (and upstream
             (string? verb)
             (same-actor? (msg-from msg) upstream))
        (skyvale-citizen-say-answer! verb)
        #f)))

(set-meta-method! :ok skyvale-citizen-on-upstream-answer)
(set-meta-method! :answer skyvale-citizen-on-upstream-answer)
(set-meta-method! :error skyvale-citizen-on-upstream-error)
(set-default-method! skyvale-citizen-on-default)
