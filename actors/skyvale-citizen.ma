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
