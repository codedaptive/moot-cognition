// The packaged ONNX classifier through the product's resolver. The root
// declares this module only with the `cross-encoder` feature.

use std::path::PathBuf;

use corpus_kit::encoder::{CrossEncoderProfile, RerankDirective};
use genius_locus_kit::cross_encoder_stage::CrossEncoderStatus;
use genius_locus_kit::encoder_activation::ModelDirectoryResolving;

use super::open_estate;
use super::support::{ids, request, NOW, QUERY};

/// Resolves `<scratch>/models/<model_id>/` through CorpusKit's resolver,
/// which returns the directory only when the four files it requires are
/// in it and `vocab.txt` matches its known sha256.
struct ScratchResolver(PathBuf);
impl ModelDirectoryResolving for ScratchResolver {
    fn model_dir_for(&self, model_id: &str) -> Option<PathBuf> {
        corpus_kit_providers::model_dir_for(model_id, &self.0)
    }
}

fn required_env(name: &str) -> PathBuf {
    std::env::var_os(name)
        .map(PathBuf::from)
        .unwrap_or_else(|| panic!("{name} must be set to run this ignored test"))
}

/// Requires `MOOT_CROSS_ENCODER_ASSETS` (its `linux/` files),
/// `MOOT_ONNX_ENCODER_ASSETS` (the ONNX graphs and weights), `ORT_DYLIB_PATH`
/// (the ONNX Runtime library) and the `test-seams` and `cross-encoder`
/// features; run ignored tests explicitly.
#[test]
#[ignore]
fn packaged_onnx_classifier_loads_once_and_applies() {
    let linux = required_env("MOOT_CROSS_ENCODER_ASSETS").join("linux");
    assert!(linux.is_dir(), "MOOT_CROSS_ENCODER_ASSETS set but linux/ subdirectory absent");
    let model_id = CrossEncoderProfile::minilm_l6().model_id;
    let graphs = required_env("MOOT_ONNX_ENCODER_ASSETS").join(&model_id).join("MsMarcoMinilmL6CrossV1");
    assert!(graphs.is_dir(), "MOOT_ONNX_ENCODER_ASSETS set but {model_id}/MsMarcoMinilmL6CrossV1/ absent");
    required_env("ORT_DYLIB_PATH");
    // The data directory goes when the test ends, pass or panic.
    let scratch = crate::scratch::ScratchDir::new("ce-packaged");
    let target = scratch.join("models").join(&model_id);
    let staged_graphs = target.join("MsMarcoMinilmL6CrossV1");
    std::fs::create_dir_all(&staged_graphs).unwrap();
    for file in ["config.json", "tokenizer.json", "model.safetensors", "vocab.txt"] {
        std::fs::copy(linux.join(file), target.join(file)).unwrap();
    }
    for entry in std::fs::read_dir(&graphs).unwrap() {
        let entry = entry.unwrap();
        std::fs::copy(entry.path(), staged_graphs.join(entry.file_name())).unwrap();
    }
    let (mut coord, h) = open_estate();
    coord.set_model_directory_resolver(Box::new(ScratchResolver(scratch.to_path_buf())));
    let first = coord
        .recall_scored(&h, request(20, Some(QUERY), None, Some(RerankDirective::apply(None))), NOW + 1000)
        .unwrap();
    let report = first.cross_encoder.as_ref().unwrap();
    assert_eq!(report.status, CrossEncoderStatus::Applied, "{report:?}");
    assert_eq!(report.backend.as_deref(), Some("onnx"));
    assert!(report.cold_load);
    assert_eq!(report.scored, report.head);
    assert_eq!(first.hits.len(), 20);
    let second = coord
        .recall_scored(&h, request(20, Some(QUERY), None, Some(RerankDirective::apply(None))), NOW + 1000)
        .unwrap();
    let r2 = second.cross_encoder.as_ref().unwrap();
    assert_eq!(r2.status, CrossEncoderStatus::Applied);
    assert!(!r2.cold_load);
    assert_eq!(ids(&second), ids(&first));
}
