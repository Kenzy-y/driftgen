use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixListener;
use std::process::Command;

fn cli() -> Command {
    let mut command = Command::new(env!("CARGO_BIN_EXE_driftgen"));
    // No test should contact the caller's compositor.
    command.env("DRIFTWM_SOCKET", "/dev/null");
    command
}

#[test]
fn rejects_stale_layout_input_and_typo_before_writing() {
    let tmp = tempfile::tempdir().unwrap();
    let path = tmp.path().join("keep.glsl");
    fs::write(&path, "keep").unwrap();
    let bad = cli()
        .args(["shader", "scenes/flow.toml", "--typo", "-o"])
        .arg(&path)
        .output()
        .unwrap();
    assert!(!bad.status.success());
    assert_eq!(fs::read_to_string(path).unwrap(), "keep");
    let stale = cli()
        .args([
            "layout",
            "scenes/studio.toml",
            "--state",
            "examples/windows.json",
            "--apply",
        ])
        .output()
        .unwrap();
    assert!(!stale.status.success());
    let preview = cli()
        .args([
            "layout",
            "scenes/studio.toml",
            "--state",
            "examples/windows.json",
        ])
        .output()
        .unwrap();
    assert!(preview.status.success());
    assert!(
        String::from_utf8(preview.stdout)
            .unwrap()
            .contains("(план)")
    );
}

#[test]
fn concurrent_move_aborts_before_first_write() {
    let tmp = tempfile::tempdir().unwrap();
    let socket = tmp.path().join("ipc.sock");
    let listener = UnixListener::bind(&socket).unwrap();
    let worker = std::thread::spawn(move || {
        let mut state: serde_json::Value =
            serde_json::from_str(include_str!("../examples/windows.json")).unwrap();
        for x in [300, 450] {
            let (mut client, _) = listener.accept().unwrap();
            let mut line = String::new();
            BufReader::new(&client).read_line(&mut line).unwrap();
            assert_eq!(line.trim(), "\"State\"");
            state["Ok"]["State"]["windows"][0]["position"][0] = x.into();
            writeln!(client, "{state}").unwrap();
            line.clear();
            assert_eq!(BufReader::new(&client).read_line(&mut line).unwrap(), 0);
        }
    });
    let result = cli()
        .env("DRIFTWM_SOCKET", socket)
        .args(["layout", "scenes/studio.toml", "--apply"])
        .output()
        .unwrap();
    assert!(!result.status.success());
    assert!(
        String::from_utf8(result.stderr)
            .unwrap()
            .contains("state changed")
    );
    worker.join().unwrap();
}

#[test]
fn shader_emission_does_not_require_a_display() {
    let tmp = tempfile::tempdir().unwrap();
    let output = tmp.path().join("live.glsl");
    let result = cli()
        .env_remove("WAYLAND_DISPLAY")
        .env_remove("DISPLAY")
        .args(["shader", "scenes/flow.toml", "--seed", "123", "-o"])
        .arg(&output)
        .output()
        .unwrap();
    assert!(result.status.success());
    let text = fs::read_to_string(output).unwrap();
    assert!(text.contains("u_camera_velocity"));
    assert!(!text.contains("u_time"));
}
