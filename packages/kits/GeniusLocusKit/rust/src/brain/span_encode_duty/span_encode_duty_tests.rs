// brain/span_encode_duty/span_encode_duty_tests.rs — the duty's Rust-side unit
// tests (the Swift-side tests are the contract's three-test spec).
// Over 150 lines: the span-encode duty's Rust-side unit tests; the conversion splits a test file only past 300 lines.

use corpus_kit::encoder::spanner;
use substrate_kernel::int8_vec;

use super::encode_batch_with;
use super::span_encode_test_support::{CountingEncoder, FakeContext, FakeEncoder, FakeWriter};

/// Liveness recheck: a drawer erased between the pending read and the
/// span write gets NO span rows and keeps bit 27 clear; its four
/// untouched siblings are encoded.
#[test]
fn in_flight_erase_skips_span_write_and_keeps_bit_clear() {
    let drawers: Vec<(String, String)> = (0..5)
        .map(|i| (format!("d-{i}"), format!("hello world foo bar baz qux quux {i}")))
        .collect();
    let context = FakeContext::new(drawers);
    context.erase_after_snapshot("d-2");
    let encoder = FakeEncoder::new();
    let writer = FakeWriter::new();

    let result = encode_batch_with(&context, Some(&encoder), &writer, 64).unwrap();

    assert_eq!(result.encoded, 4, "the four live drawers are encoded");
    assert_eq!(result.skipped, 1, "the erased drawer is skipped, not failed");
    assert_eq!(result.failed, 0);
    assert_eq!(writer.call_count(), 4, "no span write for the erased drawer");
    assert!(
        !writer.calls.lock().unwrap().iter().any(|(id, _)| id == "d-2"),
        "d-2 must have no span rows written"
    );
    assert!(!context.indexed_ids().contains(&"d-2".to_string()), "bit 27 stays clear on d-2");
}

/// Liveness recheck: a drawer rewritten between the pending read and the
/// span write gets no rows from the STALE text and keeps bit 27 clear
/// (the next pump encodes the current text).
#[test]
fn in_flight_rewrite_skips_stale_span_write() {
    let drawers = vec![
        ("d-1".to_string(), "alpha beta gamma delta epsilon zeta".to_string()),
        ("d-2".to_string(), "one two three four five six seven".to_string()),
    ];
    let context = FakeContext::new(drawers);
    context.rewrite_after_snapshot("d-2", "entirely different words now here");
    let encoder = FakeEncoder::new();
    let writer = FakeWriter::new();

    let result = encode_batch_with(&context, Some(&encoder), &writer, 64).unwrap();

    assert_eq!(result.encoded, 1);
    assert_eq!(result.encoded_source_ids, vec!["d-1".to_string()]);
    assert_eq!(result.skipped, 1, "the rewritten drawer is skipped this pump");
    assert_eq!(result.failed, 0);
    assert_eq!(writer.call_count(), 1);
    assert!(
        !writer.calls.lock().unwrap().iter().any(|(id, _)| id == "d-2"),
        "d-2 must not receive the stale span set"
    );
    assert!(!context.indexed_ids().contains(&"d-2".to_string()), "bit 27 stays clear on d-2");
}

#[test]
fn batch_is_one_publication() {
    let drawers: Vec<(String, String)> = (0..5)
        .map(|i| (format!("d-{i}"), format!("hello world foo bar baz qux quux {i}")))
        .collect();
    let context = FakeContext::new(drawers);
    let encoder = FakeEncoder::new();
    let writer = FakeWriter::new();
    let result = encode_batch_with(&context, Some(&encoder), &writer, 64).unwrap();
    assert_eq!(result.encoded, 5);
    let mut expected = vec!["begin"];
    expected.extend(std::iter::repeat("write").take(5));
    expected.push("end");
    assert_eq!(*writer.events.lock().unwrap(), expected);
}

#[test]
fn encode_five_drawers_sets_bit_and_writes_spans() {
    let drawers: Vec<(String, String)> = (0..5)
        .map(|i| (format!("d-{i}"), format!("hello world foo bar baz qux quux {i}")))
        .collect();
    let context = FakeContext::new(drawers.clone());
    let encoder = FakeEncoder::new();
    let writer = FakeWriter::new();

    let result = encode_batch_with(&context, Some(&encoder), &writer, 64).unwrap();

    assert_eq!(result.encoded, 5);
    assert_eq!(result.skipped, 0);
    assert_eq!(result.failed, 0);
    assert_eq!(result.encoded_source_ids, drawers.iter().map(|(id, _)| id.clone()).collect::<Vec<_>>());
    // All five drawer IDs must have bit-27 set.
    let indexed = context.indexed_ids();
    for (id, _) in &drawers {
        assert!(indexed.contains(id), "drawer {id} must be indexed");
    }
    // Span rows must have been written for every drawer.
    assert_eq!(writer.call_count(), 5);
}

#[test]
fn encoder_none_returns_zero_and_no_writes() {
    let drawers = vec![
        ("d-1".to_string(), "some content".to_string()),
    ];
    let context = FakeContext::new(drawers);
    let writer = FakeWriter::new();

    let result = encode_batch_with(&context, None, &writer, 64).unwrap();

    assert_eq!(result.encoded, 0);
    assert_eq!(result.skipped, 0);
    assert_eq!(result.failed, 0);
    assert_eq!(writer.call_count(), 0);
    assert!(context.indexed_ids().is_empty());
    assert!(result.encoded_source_ids.is_empty());
}

#[test]
fn spanner_words_splits_correctly() {
    let words = spanner::words("Hello, World! 42");
    assert_eq!(words, vec!["hello", "world", "42"]);
}

#[test]
fn quantize_zero_vector() {
    let (q, scale) = int8_vec::quantize(&[0.0, 0.0]);
    assert_eq!(q, vec![0, 0]);
    assert_eq!(scale, 1.0);
}

#[test]
fn quantize_round_trips_near_127() {
    let v = vec![1.0_f32, -1.0, 0.5, -0.5];
    let (q, scale) = int8_vec::quantize(&v);
    // max_abs = 1.0, scale = 1.0/127
    assert!(scale < 0.009, "scale should be ~1/127");
    assert_eq!(q[0], 127);
    assert_eq!(q[1], -127);
}

#[test]
fn batch_encodes_with_one_encoder_call() {
    let drawers: Vec<(String, String)> = (0..5)
        .map(|i| (format!("d-{i}"), format!("hello world foo bar baz qux quux {i}")))
        .collect();
    let context = FakeContext::new(drawers);
    let encoder = CountingEncoder::new();
    let writer = FakeWriter::new();

    let result = encode_batch_with(&context, Some(&encoder), &writer, 64).unwrap();

    assert_eq!(result.encoded, 5);
    assert_eq!(result.failed, 0);
    assert_eq!(encoder.calls(), 1, "the batch is one round trip through the encoder");
    assert_eq!(writer.call_count(), 5, "the vectors are dealt back to every drawer");
}

#[test]
fn batch_failure_falls_back_per_drawer() {
    let mut drawers: Vec<(String, String)> = (0..5)
        .map(|i| (format!("d-{i}"), format!("hello world foo bar baz qux quux {i}")))
        .collect();
    drawers[2].1 = "this drawer holds poison words for the encoder".to_string();
    let context = FakeContext::new(drawers);
    let encoder = CountingEncoder::new();
    let writer = FakeWriter::new();

    let result = encode_batch_with(&context, Some(&encoder), &writer, 64).unwrap();

    assert_eq!(result.encoded, 4, "the four clean drawers are encoded on their own");
    assert_eq!(result.failed, 1, "the poisoned drawer alone fails");
    assert_eq!(encoder.calls(), 6, "one batch call, then one call per drawer");
    assert!(!context.indexed_ids().contains(&"d-2".to_string()), "bit 27 stays clear for retry");
    assert!(!writer.calls.lock().unwrap().iter().any(|(id, _)| id == "d-2"));
    assert_eq!(writer.call_count(), 4);
}
