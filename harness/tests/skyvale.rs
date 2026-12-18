use std::collections::HashMap;
use std::path::PathBuf;
use std::rc::Rc;

use ma_scheme_actor::value::Value;
use ma_scheme_actor::{eval_all, new_root_env};

fn skyvale_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..")
}

fn lambda_ma_root() -> PathBuf {
    skyvale_root().join("../lambda-ma")
}

fn read_file(path: &PathBuf) -> String {
    std::fs::read_to_string(path).unwrap_or_else(|e| panic!("read {:?}: {e}", path))
}

fn eval_file(path: &PathBuf, env: &Rc<ma_scheme_actor::env::Env>) {
    eval_all(&read_file(path), env).unwrap_or_else(|e| panic!("eval {:?}: {e}", path));
}

fn empty_state_cbor() -> Vec<u8> {
    let mut bytes = Vec::new();
    ciborium::ser::into_writer(&ciborium::Value::Map(Vec::new()), &mut bytes).unwrap();
    bytes
}

fn config(runtime: &str, self_did: &str) -> HashMap<String, String> {
    let mut m = HashMap::new();
    m.insert("runtime".to_string(), runtime.to_string());
    m.insert("self".to_string(), self_did.to_string());
    m
}

fn sample_msg(from: &str, to: &str, content: Value) -> Value {
    Value::Msg(Rc::new(ma_scheme_actor::msg::MsgRecord {
        id: "test-msg".to_string(),
        from: from.to_string(),
        to: to.to_string(),
        created_at: 0,
        exp: 0,
        reply_to: None,
        msg_type: "application/vnd.ma.rpc.request".to_string(),
        content_type: "application/vnd.ma.term".to_string(),
        content,
    }))
}

fn say_event(
    env: &Rc<ma_scheme_actor::env::Env>,
    actor: &str,
    protocol: &str,
    text: &str,
) -> Value {
    let escaped = text.replace('\\', "\\\\").replace('"', "\\\"");
    eval_all(
        &format!(
            "(list :event :say (make-map \"actor\" \"{actor}\" \"protocol\" \"{protocol}\") \"{escaped}\")"
        ),
        env,
    )
    .unwrap()
}

fn eval_string(src: &str, env: &Rc<ma_scheme_actor::env::Env>) -> String {
    match eval_all(src, env).unwrap() {
        Value::Str(s) => s.to_string(),
        other => panic!("expected string, got {other}"),
    }
}

fn eval_bool(src: &str, env: &Rc<ma_scheme_actor::env::Env>) -> bool {
    match eval_all(src, env).unwrap() {
        Value::Bool(b) => b,
        other => panic!("expected bool, got {other}"),
    }
}

fn eval_int(src: &str, env: &Rc<ma_scheme_actor::env::Env>) -> i64 {
    match eval_all(src, env).unwrap() {
        Value::Int(i) => i,
        other => panic!("expected int, got {other}"),
    }
}

fn list_items(v: &Value) -> Vec<Value> {
    let mut out = Vec::new();
    let mut cur = v.clone();
    loop {
        match cur {
            Value::Pair(pair) => {
                out.push(pair.0.clone());
                cur = pair.1.clone();
            }
            _ => break,
        }
    }
    out
}

const STUBS: &str = r#"
(define (ma-send! target term)
  (inc-prop! "sent-count" 1)
  (let ((n (number->string (get-prop "sent-count"))))
    (set-prop! (string-append "sent-target:" n) target)
    (set-prop! (string-append "sent-term:" n) term)))
(define (ma-reply! msg term)
  (inc-prop! "reply-count" 1)
  (set-prop! (string-append "reply-term:" (number->string (get-prop "reply-count"))) term))
(define (ma-save-state!) #f)
(define (ma-random n) 42)
(define (ma-end) #f)
(define (ma-set-behaviour! cid) #f)
"#;

fn room_env() -> Rc<ma_scheme_actor::env::Env> {
    ma_scheme_actor::state::load_from_cbor(&empty_state_cbor()).unwrap();
    let env = new_root_env();
    ma_scheme_actor::state::install(&env);
    ma_scheme_actor::msg::install(&env);
    ma_scheme_actor::state::set_config(config("did:ma:runtime", "did:ma:runtime#skyvale"));
    let base = lambda_ma_root();
    for rel in [
        "scheme-actor/stdlib.ma",
        "scheme-actor/actor.ma",
        "scheme-actor/state.ma",
        "scheme-actor/node.ma",
        "actors/room.ma",
    ] {
        eval_file(&base.join(rel), &env);
    }
    let root = skyvale_root();
    eval_file(&root.join("actors/skyvale-lib.ma"), &env);
    eval_file(&root.join("actors/skyvale-room.ma"), &env);
    eval_all(STUBS, &env).unwrap();
    eval_all(
        r#"
        (set-init-prop! "name" "Skyvale")
        (set-init-prop! "nick" "Skyvale")
        (set-init-prop! "description" "Skyvale · public square.")
        (set-init-prop! "public" "true")
        (define (test-add-citizen! actor name role)
          (remember-child!
            (make-map "actor" actor
                      "kind" "agent"
                      "protocol" "/ma/skyvale/citizen/0.0.1"
                      "parent" "did:ma:runtime#skyvale"
                      "name" name
                      "nick" name
                      "description" role)))
        (test-add-citizen! "did:ma:runtime#kiri" "Kiri" "Kiri")
        (test-add-citizen! "did:ma:runtime#sol" "Sol" "Sol")
        (test-add-citizen! "did:ma:runtime#nell" "Nell" "Nell")
        (test-add-citizen! "did:ma:runtime#finn" "Finn" "Finn")
        (test-add-citizen! "did:ma:runtime#mira" "Mira" "Mira")
        "#,
        &env,
    )
    .unwrap();
    env
}

fn citizen_env() -> Rc<ma_scheme_actor::env::Env> {
    ma_scheme_actor::state::load_from_cbor(&empty_state_cbor()).unwrap();
    let env = new_root_env();
    ma_scheme_actor::state::install(&env);
    ma_scheme_actor::msg::install(&env);
    ma_scheme_actor::state::set_config(config("did:ma:runtime", "did:ma:runtime#kiri"));
    let base = lambda_ma_root();
    for rel in [
        "scheme-actor/stdlib.ma",
        "scheme-actor/actor.ma",
        "scheme-actor/state.ma",
        "scheme-actor/node.ma",
        "actors/agent.ma",
    ] {
        eval_file(&base.join(rel), &env);
    }
    let root = skyvale_root();
    eval_file(&root.join("actors/skyvale-lib.ma"), &env);
    eval_file(&root.join("actors/skyvale-citizen.ma"), &env);
    eval_all(STUBS, &env).unwrap();
    eval_all(
        r#"
        (set-init-prop! "name" "Kiri")
        (set-init-prop! "nick" "Kiri")
        (set-init-prop! "role" "Kiri")
        (set-init-prop! "description" "A Skyvale citizen.")
        "#,
        &env,
    )
    .unwrap();
    env
}

fn oracle_env() -> Rc<ma_scheme_actor::env::Env> {
    ma_scheme_actor::state::load_from_cbor(&empty_state_cbor()).unwrap();
    let env = new_root_env();
    ma_scheme_actor::state::install(&env);
    ma_scheme_actor::msg::install(&env);
    ma_scheme_actor::state::set_config(config("did:ma:runtime", "did:ma:runtime#oracle"));
    let base = lambda_ma_root();
    for rel in [
        "scheme-actor/stdlib.ma",
        "scheme-actor/actor.ma",
        "scheme-actor/state.ma",
    ] {
        eval_file(&base.join(rel), &env);
    }
    let root = skyvale_root();
    eval_file(&root.join("actors/skyvale-lib.ma"), &env);
    eval_file(&root.join("actors/skyvale-oracle.ma"), &env);
    eval_all(STUBS, &env).unwrap();
    env
}

#[test]
fn room_presence_say_notes_and_look_use_the_standard_room_map() {
    let env = room_env();

    env.define(
        Rc::from("m-enter"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::symbol(":enter"),
        ),
    );
    eval_all("(on-message m-enter)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:1\")) :ok)",
        &env
    ));
    assert_eq!(
        eval_string("(ctx-text (child-ctx \"did:ma:alice\") \"kind\")", &env),
        "h00man"
    );

    env.define(
        Rc::from("m-say"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![Value::symbol(":say"), Value::str("hello")]),
        ),
    );
    eval_all("(on-message m-say)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:2\")) :ok)",
        &env
    ));
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:2\")))", &env),
        "Posted to the public square. Read with :look."
    );
    assert_eq!(eval_int("(list-length (get-prop \"notes\"))", &env), 1);
    assert_eq!(
        eval_string("(map-ref (car (get-prop \"notes\")) \"text\" \"\")", &env),
        "hello"
    );

    env.define(
        Rc::from("m-look"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::symbol(":look"),
        ),
    );
    eval_all("(on-message m-look)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:3\")) :ok)",
        &env
    ));
    assert_eq!(
        eval_string(
            "(ctx-text (car (cdr (get-prop \"reply-term:3\"))) \"protocol\")",
            &env
        ),
        "/ma/skyvale/room/0.0.1"
    );
    assert_eq!(
        eval_string(
            "(map-ref (car (map-ref (car (cdr (get-prop \"reply-term:3\"))) \"notes\" '())) \"text\" \"\")",
            &env
        ),
        "hello"
    );

    env.define(
        Rc::from("m-leave"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::symbol(":leave"),
        ),
    );
    eval_all("(on-message m-leave)", &env).unwrap();
    assert!(!eval_bool("(map? (child-ctx \"did:ma:alice\"))", &env));
}

#[test]
fn room_say_requires_visible_presence_and_rejects_empty_note() {
    let env = room_env();
    env.define(
        Rc::from("m-say"),
        sample_msg(
            "did:ma:stranger",
            "did:ma:runtime#skyvale",
            Value::list(vec![Value::symbol(":say"), Value::str("hello")]),
        ),
    );
    eval_all("(on-message m-say)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:1\")) :error)",
        &env
    ));

    env.define(
        Rc::from("m-enter"),
        sample_msg(
            "did:ma:bob",
            "did:ma:runtime#skyvale",
            Value::symbol(":enter"),
        ),
    );
    eval_all("(on-message m-enter)", &env).unwrap();
    let long = "x".repeat(141);
    env.define(
        Rc::from("m-longsay"),
        sample_msg(
            "did:ma:bob",
            "did:ma:runtime#skyvale",
            Value::list(vec![Value::symbol(":say"), Value::str(long.as_str())]),
        ),
    );
    eval_all("(on-message m-longsay)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:3\")) :ok)",
        &env
    ));
    assert_eq!(
        eval_string("(map-ref (car (get-prop \"notes\")) \"text\" \"\")", &env),
        long
    );

    env.define(
        Rc::from("m-emptysay"),
        sample_msg(
            "did:ma:bob",
            "did:ma:runtime#skyvale",
            Value::list(vec![Value::symbol(":say"), Value::str("")]),
        ),
    );
    eval_all("(on-message m-emptysay)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:4\")) :error)",
        &env
    ));
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:4\")))", &env),
        "Public notes must not be empty."
    );
}

#[test]
fn room_tasks_work_log_ask_solve_and_who() {
    let env = room_env();
    env.define(
        Rc::from("m-task"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![
                Value::symbol(":task"),
                Value::str("sum"),
                Value::str("11"),
                Value::str("12"),
            ]),
        ),
    );
    eval_all("(on-message m-task)", &env).unwrap();
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:1\")))", &env),
        "Finn · 23"
    );
    assert_eq!(eval_int("(list-length (get-prop \"work-log\"))", &env), 1);

    env.define(
        Rc::from("m-work"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::symbol(":work"),
        ),
    );
    eval_all("(on-message m-work)", &env).unwrap();
    let work = eval_string("(car (cdr (get-prop \"reply-term:2\")))", &env);
    assert!(
        work.contains("Finn · sum · completed a guest task"),
        "{work}"
    );

    env.define(
        Rc::from("m-count"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![
                Value::symbol(":task"),
                Value::str("count"),
                Value::str("hello"),
                Value::str("world"),
            ]),
        ),
    );
    eval_all("(on-message m-count)", &env).unwrap();
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:3\")))", &env),
        "Mira · 2 words, 11 characters"
    );

    env.define(
        Rc::from("m-sort"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![
                Value::symbol(":task"),
                Value::str("sort"),
                Value::str("b"),
                Value::str("a"),
            ]),
        ),
    );
    eval_all("(on-message m-sort)", &env).unwrap();
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:4\")))", &env),
        "Nell · a b"
    );

    env.define(
        Rc::from("m-ask"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![
                Value::symbol(":ask"),
                Value::str("Kiri"),
                Value::str("What is a rainbow?"),
            ]),
        ),
    );
    eval_all("(on-message m-ask)", &env).unwrap();
    let answer = eval_string("(car (cdr (get-prop \"reply-term:5\")))", &env);
    assert!(answer.starts_with("Kiri · "), "{answer}");
    assert!(answer.contains("rainbow"), "{answer}");

    env.define(
        Rc::from("m-solve"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![Value::symbol(":solve"), Value::str("2+2")]),
        ),
    );
    eval_all("(on-message m-solve)", &env).unwrap();
    let solved = eval_string("(car (cdr (get-prop \"reply-term:6\")))", &env);
    assert!(solved.ends_with(" · 4"), "{solved}");

    env.define(
        Rc::from("m-who"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::symbol(":who"),
        ),
    );
    eval_all("(on-message m-who)", &env).unwrap();
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:7\")))", &env),
        "Kiri, Sol, Nell, Finn and Mira · 0 guest seats in use."
    );
}

#[test]
fn room_say_and_emote_broadcast_standard_room_events() {
    let env = room_env();
    env.define(
        Rc::from("m-enter"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::symbol(":enter"),
        ),
    );
    eval_all("(on-message m-enter)", &env).unwrap();
    let before = eval_int("(get-prop \"sent-count\")", &env);

    env.define(
        Rc::from("m-say"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![Value::symbol(":say"), Value::str("hello")]),
        ),
    );
    eval_all("(on-message m-say)", &env).unwrap();
    env.define(
        Rc::from("m-emote"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![Value::symbol(":emote"), Value::str("waves")]),
        ),
    );
    eval_all("(on-message m-emote)", &env).unwrap();
    assert!(eval_bool("(equal? (get-prop \"reply-term:3\") :ok)", &env));

    let after = eval_int("(get-prop \"sent-count\")", &env);
    let mut saw_say = false;
    let mut saw_emote = false;
    for i in (before + 1)..=after {
        let term = eval_all(&format!("(get-prop \"sent-term:{i}\")"), &env).unwrap();
        let items = list_items(&term);
        if items.len() == 4
            && items[0] == Value::symbol(":event")
            && items[1] == Value::symbol(":say")
            && items[3] == Value::str("hello")
        {
            saw_say = true;
        }
        if items.len() == 4
            && items[0] == Value::symbol(":event")
            && items[1] == Value::symbol(":emote")
            && items[3] == Value::str("waves")
        {
            saw_emote = true;
        }
    }
    assert!(saw_say, "missing :event :say broadcast");
    assert!(saw_emote, "missing :event :emote broadcast");
    assert_eq!(
        eval_string("(map-ref (car (get-prop \"notes\")) \"text\" \"\")", &env),
        "hello"
    );
    assert_eq!(eval_int("(list-length (get-prop \"notes\"))", &env), 1);
}

#[test]
fn room_relays_questions_to_configured_oracle_and_delivers_answers() {
    let env = room_env();
    eval_all(
        r#"(set-init-prop! "oracle-url" "did:ma:runtime#oracle")"#,
        &env,
    )
    .unwrap();
    env.define(
        Rc::from("m-ask"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#skyvale",
            Value::list(vec![
                Value::symbol(":ask"),
                Value::str("Kiri"),
                Value::str("What is a rainbow?"),
            ]),
        ),
    );
    eval_all("(on-message m-ask)", &env).unwrap();
    let ack = eval_string("(car (cdr (get-prop \"reply-term:1\")))", &env);
    assert!(ack.contains("queued"), "{ack}");
    assert_eq!(
        eval_string("(get-prop \"sent-target:1\")", &env),
        "did:ma:runtime#oracle"
    );
    let qid = eval_string("(car (cdr (get-prop \"sent-term:1\")))", &env);
    assert_eq!(qid, "1-test-msg");
    assert_eq!(
        eval_string("(car (cdr (cdr (get-prop \"sent-term:1\"))))", &env),
        "Kiri"
    );
    assert_eq!(
        eval_string("(car (cdr (cdr (cdr (get-prop \"sent-term:1\")))))", &env),
        "What is a rainbow?"
    );

    env.define(
        Rc::from("m-bad-answer"),
        sample_msg(
            "did:ma:runtime#other",
            "did:ma:runtime#skyvale",
            Value::list(vec![
                Value::symbol(":answer"),
                Value::str(qid.as_str()),
                Value::str("not the oracle"),
            ]),
        ),
    );
    eval_all("(on-message m-bad-answer)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:2\")) :error)",
        &env
    ));
    assert_eq!(
        eval_int("(list-length (get-prop \"pending-questions\"))", &env),
        1
    );

    env.define(
        Rc::from("m-answer"),
        sample_msg(
            "did:ma:runtime#oracle",
            "did:ma:runtime#skyvale",
            Value::list(vec![
                Value::symbol(":answer"),
                Value::str(qid.as_str()),
                Value::str("A rainbow is sunlight split into colours by falling water drops."),
            ]),
        ),
    );
    eval_all("(on-message m-answer)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:3\")) :ok)",
        &env
    ));
    assert_eq!(
        eval_int("(list-length (get-prop \"pending-questions\"))", &env),
        0
    );
    assert_eq!(
        eval_string("(get-prop \"sent-target:2\")", &env),
        "did:ma:alice"
    );
    assert!(eval_bool(
        "(equal? (car (get-prop \"sent-term:2\")) :answer)",
        &env
    ));
    assert_eq!(
        eval_string("(car (cdr (get-prop \"sent-term:2\")))", &env),
        qid
    );
    assert_eq!(
        eval_string("(car (cdr (cdr (get-prop \"sent-term:2\"))))", &env),
        "Kiri · A rainbow is sunlight split into colours by falling water drops."
    );
}

#[test]
fn citizen_agent_answers_its_own_ask_and_task_verbs() {
    let env = citizen_env();
    env.define(
        Rc::from("m-ask"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#kiri",
            Value::list(vec![
                Value::symbol(":ask"),
                Value::str("What is a rainbow?"),
            ]),
        ),
    );
    eval_all("(on-message m-ask)", &env).unwrap();
    let answer = eval_string("(car (cdr (get-prop \"reply-term:1\")))", &env);
    assert!(answer.starts_with("Kiri · "), "{answer}");
    assert!(answer.contains("rainbow"), "{answer}");

    env.define(
        Rc::from("m-task"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#kiri",
            Value::list(vec![
                Value::symbol(":task"),
                Value::str("sum"),
                Value::str("1"),
                Value::str("2"),
                Value::str("3"),
            ]),
        ),
    );
    eval_all("(on-message m-task)", &env).unwrap();
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:2\")))", &env),
        "Kiri · 6"
    );

    env.define(
        Rc::from("m-help"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#kiri",
            Value::symbol(":help"),
        ),
    );
    eval_all("(on-message m-help)", &env).unwrap();
    let help = eval_string("(car (cdr (get-prop \"reply-term:3\")))", &env);
    assert!(help.contains(":ask <question>"), "{help}");
    assert!(help.contains(":task <sum|count|sort>"), "{help}");
}

#[test]
fn citizen_answers_when_addressed_in_a_room_say() {
    let env = citizen_env();
    eval_all(
        r#"
        (set-prop! "upstream-url" "did:ma:upstream#skyvale")
        "#,
        &env,
    )
    .unwrap();

    // Prefixed (case-insensitively) with the citizen name: only Kiri reacts,
    // even though Sol is also named later in the text.
    env.define(
        Rc::from("m-event"),
        sample_msg(
            "did:ma:runtime#skyvale",
            "did:ma:runtime#kiri",
            say_event(
                &env,
                "did:ma:alice",
                "/ma/agent/0.0.1",
                "kiri hvor stor er regnbuen fra Sol?",
            ),
        ),
    );
    eval_all("(on-message m-event)", &env).unwrap();
    assert_eq!(eval_int("(get-prop \"sent-count\")", &env), 1);
    assert_eq!(
        eval_string("(get-prop \"skyvale-room\")", &env),
        "did:ma:runtime#skyvale"
    );
    assert_eq!(
        eval_string("(get-prop \"sent-target:1\")", &env),
        "did:ma:upstream#skyvale"
    );
    assert!(eval_bool(
        "(equal? (get-prop \"sent-term:1\") (list :ask \"Kiri\" \"kiri hvor stor er regnbuen fra Sol?\"))",
        &env
    ));

    // The name later in the text is not an address.
    env.define(
        Rc::from("m-late-name"),
        sample_msg(
            "did:ma:runtime#skyvale",
            "did:ma:runtime#kiri",
            say_event(
                &env,
                "did:ma:alice",
                "/ma/agent/0.0.1",
                "Hva sier du, Kiri?",
            ),
        ),
    );
    eval_all("(on-message m-late-name)", &env).unwrap();
    assert_eq!(eval_int("(get-prop \"sent-count\")", &env), 1);

    // A name prefix inside a longer word is not an address either.
    env.define(
        Rc::from("m-kirill"),
        sample_msg(
            "did:ma:runtime#skyvale",
            "did:ma:runtime#kiri",
            say_event(
                &env,
                "did:ma:alice",
                "/ma/agent/0.0.1",
                "Kirill, hva sier du?",
            ),
        ),
    );
    eval_all("(on-message m-kirill)", &env).unwrap();
    assert_eq!(eval_int("(get-prop \"sent-count\")", &env), 1);

    // Speech from another citizen never triggers a reply loop.
    env.define(
        Rc::from("m-citizen-say"),
        sample_msg(
            "did:ma:runtime#skyvale",
            "did:ma:runtime#kiri",
            say_event(
                &env,
                "did:ma:runtime#sol",
                "/ma/skyvale/citizen/0.0.1",
                "Kiri hva sier du?",
            ),
        ),
    );
    eval_all("(on-message m-citizen-say)", &env).unwrap();
    assert_eq!(eval_int("(get-prop \"sent-count\")", &env), 1);

    // A bare text answer from the upstream is said back into the room, with
    // any role prefix stripped.
    env.define(
        Rc::from("m-reply"),
        sample_msg(
            "did:ma:upstream#skyvale",
            "did:ma:runtime#kiri",
            Value::str("Kiri · Regnbuen er 1,5 meter."),
        ),
    );
    eval_all("(on-message m-reply)", &env).unwrap();
    assert_eq!(eval_int("(get-prop \"sent-count\")", &env), 2);
    assert_eq!(
        eval_string("(get-prop \"sent-target:2\")", &env),
        "did:ma:runtime#skyvale"
    );
    assert!(eval_bool(
        "(equal? (get-prop \"sent-term:2\") (list :say \"Regnbuen er 1,5 meter.\"))",
        &env
    ));

    // An error term from the upstream is also said in the room.
    env.define(
        Rc::from("m-upstream-error"),
        sample_msg(
            "did:ma:upstream#skyvale",
            "did:ma:runtime#kiri",
            Value::list(vec![Value::symbol(":error"), Value::str("boom")]),
        ),
    );
    eval_all("(on-message m-upstream-error)", &env).unwrap();
    assert_eq!(eval_int("(get-prop \"sent-count\")", &env), 3);
    assert!(eval_bool(
        "(equal? (get-prop \"sent-term:3\") (list :say \"upstream error: boom\"))",
        &env
    ));

    // A reply from a different DID is ignored.
    env.define(
        Rc::from("m-spoof"),
        sample_msg(
            "did:ma:other#skyvale",
            "did:ma:runtime#kiri",
            Value::str("falskt"),
        ),
    );
    eval_all("(on-message m-spoof)", &env).unwrap();
    assert_eq!(eval_int("(get-prop \"sent-count\")", &env), 3);

    // With no upstream configured, a mention produces a visible error say.
    eval_all("(set-prop! \"upstream-url\" \"\")", &env).unwrap();
    env.define(
        Rc::from("m-no-upstream"),
        sample_msg(
            "did:ma:runtime#skyvale",
            "did:ma:runtime#kiri",
            say_event(&env, "did:ma:alice", "/ma/agent/0.0.1", "Kiri er du der?"),
        ),
    );
    eval_all("(on-message m-no-upstream)", &env).unwrap();
    assert_eq!(eval_int("(get-prop \"sent-count\")", &env), 4);
    assert!(eval_bool(
        "(equal? (get-prop \"sent-term:4\") (list :say \"upstream is not configured (set upstream-url)\"))",
        &env
    ));
}

#[test]
fn oracle_service_answers_ask_and_question_without_room_state() {
    let env = oracle_env();
    env.define(
        Rc::from("m-ask"),
        sample_msg(
            "did:ma:alice",
            "did:ma:runtime#oracle",
            Value::list(vec![Value::symbol(":ask"), Value::str("2+2")]),
        ),
    );
    eval_all("(on-message m-ask)", &env).unwrap();
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:1\")))", &env),
        "4"
    );

    env.define(
        Rc::from("m-question"),
        sample_msg(
            "did:ma:runtime#skyvale",
            "did:ma:runtime#oracle",
            Value::list(vec![
                Value::symbol(":question"),
                Value::str("q1"),
                Value::str("Kiri"),
                Value::str("What is a rainbow?"),
            ]),
        ),
    );
    eval_all("(on-message m-question)", &env).unwrap();
    assert!(eval_bool(
        "(equal? (car (get-prop \"reply-term:2\")) :answer)",
        &env
    ));
    assert_eq!(
        eval_string("(car (cdr (get-prop \"reply-term:2\")))", &env),
        "q1"
    );
    assert_eq!(
        eval_string("(car (cdr (cdr (get-prop \"reply-term:2\"))))", &env),
        "A rainbow is sunlight split into colours by falling water drops."
    );
}
