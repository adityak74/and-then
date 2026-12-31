//! Turns one recording into words, on this machine: andthen-hear <model.tzf> <silero_vad.onnx> <language> [names to expect]
//! In: 16 kHz mono 32-bit float samples on standard input. Out: the words as plain UTF-8.
//! It is a program of its own so that nothing that goes wrong in here can reach the app that holds the writer's draft.
use std::io::{Read, Write};

fn run() -> Result<String, String> {
    let a: Vec<String> = std::env::args().collect();
    if a.len() < 4 { return Err("usage: andthen-hear <model.tzf> <silero_vad.onnx> <language> [names to expect]".into()); }
    let mut raw = Vec::new();
    std::io::stdin().lock().read_to_end(&mut raw).map_err(|e| e.to_string())?;
    let pcm: Vec<f32> = raw.chunks_exact(4).map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]])).map(|x| if x.is_finite() { x.clamp(-1.0, 1.0) } else { 0.0 }).collect();
    drop(raw);
    let mut models = tinyasr::Models::load_file(&a[1], &a[2])?;
    models.set_threads(std::thread::available_parallelism().map_or(1, |n| (n.get() / 2).clamp(1, 4)));
    let mut t = tinyasr::Transcription::new(&models, &a[3], tinyasr::DEFAULT_BEAM)?;
    if let Some(names) = a.get(4).filter(|n| !n.trim().is_empty()) { t.set_context(&[(names.as_str(), 1.0)], tinyasr::DEFAULT_CONTEXT_SCORE); }
    t.push(&pcm);
    t.finish();
    let words: Vec<String> = t.flatten().map(|w| w.text.trim().to_string()).filter(|w| !w.is_empty()).collect();
    Ok(words.join(" "))
}

fn main() {
    match run() {
        Ok(s) => { let _ = std::io::stdout().write_all(s.as_bytes()); }
        Err(e) => { eprintln!("{e}"); std::process::exit(1); }
    }
}
