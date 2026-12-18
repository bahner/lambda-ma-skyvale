; Skyvale oracle service actor.
; Extends /ma/scheme/state/0.0.1 (a plain service actor, not a spatial node).
; The room's local answers share the same pure rules; this actor is
; addressable directly as a full DID-URL for :ask and :question.

(define (oracle-help-text)
  "Skyvale oracle help
  :ask <question>                answer a question
  :question <id> <role> <text>   answer with [:answer, id, text]
  :help                          show this help")

(set-rpc-method! :help
  (lambda (args msg) (reply-ok-with msg (oracle-help-text))))

(set-cmd-method! :ask
  (lambda (args msg)
    (if (null? args)
        (reply-error msg "usage: :ask <question>")
        (reply-ok-with msg (skyvale-answer "Oracle" (join-words args))))))

(set-cmd-method! :question
  (lambda (args msg)
    (if (< (list-length args) 3)
        (reply-error msg "usage: :question <id> <role> <text>")
        (let* ((id (car args))
               (role (car (cdr args)))
               (text (join-words (cdr (cdr args)))))
          (ma-reply! msg (list :answer id (skyvale-answer role text)))))))
