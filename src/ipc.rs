//! One local, line-delimited JSON connection per interaction with driftwm.
use anyhow::{Context, Result, bail, ensure};
use driftgen_core::{Move, Window};
use serde::Deserialize;
use serde_json::{Value, json};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::sync::mpsc::{self, RecvTimeoutError};
use std::time::Duration;
use std::{env, fs, thread};

#[derive(Deserialize)]
struct Snapshot {
    windows: Vec<Window>,
}

fn windows(mut value: Value) -> Result<Vec<Window>> {
    if let Some(ok) = value.get_mut("Ok") {
        value = ok.take();
    }
    if let Some(state) = value.get_mut("State") {
        value = state.take();
    }
    let mut snapshot: Snapshot = serde_json::from_value(value)?;
    snapshot.windows.sort_by_key(|w| w.id);
    Ok(snapshot.windows)
}

struct Client(BufReader<UnixStream>);

impl Client {
    fn connect() -> Result<Self> {
        let path = match env::var_os("DRIFTWM_SOCKET") {
            Some(path) => PathBuf::from(path),
            None => PathBuf::from(env::var("XDG_RUNTIME_DIR")?)
                .join("driftwm")
                .join(format!("ipc-{}.sock", env::var("WAYLAND_DISPLAY")?)),
        };
        let socket =
            UnixStream::connect(&path).with_context(|| format!("connect to {}", path.display()))?;
        socket.set_read_timeout(Some(Duration::from_secs(5)))?;
        socket.set_write_timeout(Some(Duration::from_secs(5)))?;
        Ok(Self(BufReader::new(socket)))
    }

    fn request(&mut self, request: Value) -> Result<Value> {
        self.0
            .get_mut()
            .write_all(format!("{request}\n").as_bytes())?;
        let mut line = String::new();
        ensure!(self.0.read_line(&mut line)? > 0, "driftwm disconnected");
        let mut reply: Value = serde_json::from_str(&line)?;
        if let Some(reason) = reply.get("Err") {
            bail!("driftwm: {reason}");
        }
        Ok(reply.get_mut("Ok").context("invalid driftwm reply")?.take())
    }
}

pub fn snapshot(source: &str) -> Result<Vec<Window>> {
    if source == "live" {
        windows(Client::connect()?.request(json!("State"))?)
    } else {
        windows(serde_json::from_slice(&fs::read(source)?)?)
    }
}

pub fn apply(mut expected: Vec<Window>, moves: &[Move]) -> Result<()> {
    let mut client = Client::connect()?;
    for (i, m) in moves.iter().enumerate() {
        let current = windows(client.request(json!("State"))?)?;
        ensure!(
            expected == current,
            "state changed after {i} moves, stopping"
        );
        let reply = client
            .request(json!({"Move":{"window":m.id,"to":m.to}}))
            .with_context(|| format!("stopped after {i} moves"))?;
        ensure!(
            reply["Position"] == json!({"x":m.to[0],"y":m.to[1]}),
            "unexpected position for window {}",
            m.id
        );
        let win = expected
            .iter_mut()
            .find(|w| w.id == m.id)
            .context("stale plan")?;
        win.position = m.to;
    }
    Ok(())
}

pub fn reload() -> Result<()> {
    Client::connect()?.request(json!({"Action":"reload-config"}))?;
    Ok(())
}

fn stream(tx: &mpsc::SyncSender<Result<Vec<Window>>>) -> Result<()> {
    let mut client = Client::connect()?;
    client.request(json!("Subscribe"))?;
    client.0.get_mut().set_read_timeout(None)?;
    let mut previous = None;
    for line in client.0.lines() {
        let current = windows(serde_json::from_str(&line?)?)?;
        // Camera and window title changes do not affect halo geometry.
        if previous.as_ref() != Some(&current) {
            tx.send(Ok(current.clone()))?;
            previous = Some(current);
        }
    }
    bail!("driftwm subscription closed")
}

/// Coalesce drags and bursts of focus events. The bounded queue avoids a backlog.
pub fn watch(mut update: impl FnMut(&[Window]) -> Result<()>) -> Result<()> {
    let (tx, rx) = mpsc::sync_channel(1);
    thread::spawn(move || {
        if let Err(e) = stream(&tx) {
            let _ = tx.send(Err(e));
        }
    });
    let mut last = rx.recv()??;
    update(&last)?;
    loop {
        last = rx.recv()??;
        loop {
            match rx.recv_timeout(Duration::from_millis(350)) {
                Ok(next) => last = next?,
                Err(RecvTimeoutError::Timeout) => break,
                Err(RecvTimeoutError::Disconnected) => bail!("subscription closed"),
            }
        }
        update(&last)?;
    }
}
