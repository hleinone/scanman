//! A tiny HTTP server for tests: answers each request with the next canned reply and keeps
//! what was asked. Made-up replies only; no real API is ever called in tests.

use std::collections::VecDeque;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::TcpListener;
use std::sync::{Arc, Mutex};

/// A canned reply.
#[derive(Debug, Clone)]
pub struct MockReply {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub body: String,
}

impl MockReply {
    pub fn json(status: u16, body: serde_json::Value) -> Self {
        Self { status, headers: vec![("content-type".into(), "application/json".into())], body: body.to_string() }
    }

    /// The API's error shape.
    pub fn error(status: u16, message: &str) -> Self {
        Self::json(status, serde_json::json!({"type": "error", "error": {"type": "error", "message": message}}))
    }

    pub fn header(mut self, name: &str, value: &str) -> Self {
        self.headers.push((name.into(), value.into()));
        self
    }

    /// A server-sent event stream of `(event, data)` pairs.
    pub fn events(events: &[(&str, serde_json::Value)]) -> Self {
        let body = events.iter().map(|(name, data)| format!("event: {name}\ndata: {data}\n\n")).collect();
        Self { status: 200, headers: vec![("content-type".into(), "text/event-stream".into())], body }
    }

    /// A streamed reply of one text block, `text`, sent in small pieces, ending normally.
    pub fn text_stream(text: &str) -> Self {
        use serde_json::json;
        let mut events = vec![
            ("message_start", json!({"type": "message_start", "message": {"id": "msg_1"}})),
            (
                "content_block_start",
                json!({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}),
            ),
        ];
        let chars: Vec<char> = text.chars().collect();
        for piece in chars.chunks(9) {
            let piece: String = piece.iter().collect();
            events.push((
                "content_block_delta",
                json!({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": piece}}),
            ));
        }
        events.push(("content_block_stop", json!({"type": "content_block_stop", "index": 0})));
        events.push(("message_delta", json!({"type": "message_delta", "delta": {"stop_reason": "end_turn"}})));
        events.push(("message_stop", json!({"type": "message_stop"})));
        Self::events(&events)
    }
}

/// A request the server got: header names in lower case.
#[derive(Debug, Clone)]
pub struct Recorded {
    pub method: String,
    pub path: String,
    pub headers: Vec<(String, String)>,
    pub body: String,
}

impl Recorded {
    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers.iter().find(|(n, _)| n == name).map(|(_, v)| v.as_str())
    }

    pub fn json(&self) -> serde_json::Value {
        serde_json::from_str(&self.body).expect("a JSON body")
    }
}

#[derive(Clone)]
pub struct MockServer {
    pub url: String,
    replies: Arc<Mutex<VecDeque<MockReply>>>,
    requests: Arc<Mutex<Vec<Recorded>>>,
}

impl MockServer {
    pub fn start(replies: Vec<MockReply>) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        let server = Self { url, replies: Arc::new(Mutex::new(replies.into())), requests: Arc::default() };
        let inner = server.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                let inner = inner.clone();
                std::thread::spawn(move || inner.answer(stream));
            }
        });
        server
    }

    /// Adds replies for later requests.
    pub fn push(&self, reply: MockReply) {
        self.replies.lock().unwrap().push_back(reply);
    }

    pub fn requests(&self) -> Vec<Recorded> {
        self.requests.lock().unwrap().clone()
    }

    fn answer(&self, stream: std::net::TcpStream) {
        let mut reader = BufReader::new(stream.try_clone().unwrap());
        let mut line = String::new();
        if reader.read_line(&mut line).unwrap_or(0) == 0 {
            return;
        }
        let mut parts = line.split_whitespace();
        let (method, path) = (parts.next().unwrap_or("").to_owned(), parts.next().unwrap_or("").to_owned());
        let mut headers = Vec::new();
        loop {
            let mut header = String::new();
            reader.read_line(&mut header).unwrap();
            let header = header.trim_end();
            if header.is_empty() {
                break;
            }
            if let Some((name, value)) = header.split_once(':') {
                headers.push((name.trim().to_lowercase(), value.trim().to_owned()));
            }
        }
        let length = headers.iter().find(|(n, _)| n == "content-length").and_then(|(_, v)| v.parse().ok()).unwrap_or(0);
        let mut body = vec![0; length];
        reader.read_exact(&mut body).unwrap();
        self.requests.lock().unwrap().push(Recorded {
            method,
            path,
            headers,
            body: String::from_utf8_lossy(&body).into_owned(),
        });
        let reply = self.replies.lock().unwrap().pop_front().unwrap_or_else(|| MockReply::error(500, "no reply left"));
        let mut out = stream;
        let mut head =
            format!("HTTP/1.1 {} X\r\ncontent-length: {}\r\nconnection: close\r\n", reply.status, reply.body.len());
        for (name, value) in &reply.headers {
            head.push_str(&format!("{name}: {value}\r\n"));
        }
        head.push_str("\r\n");
        _ = out.write_all(head.as_bytes());
        _ = out.write_all(reply.body.as_bytes());
    }
}
