//! `EstateCoordinator::span_encoder_for_lane`: The span encoder `lane` uses for `handle`: the
//! registered (recall) encoder, which the bulk lanes share while `encoder.bulk_compute_unit` equals
//! `encoder.compute_unit`.

use super::*;

impl EstateCoordinator {
    /// The span encoder `lane` uses for `handle`: the registered (recall)
    /// encoder, which the bulk lanes share while `encoder.bulk_compute_unit`
    /// equals `encoder.compute_unit`. When an operator set a different bulk
    /// unit, the bulk lanes get their own encoder of the same model on that
    /// unit, built on the first bulk request, watched for the estate's lane
    /// (`watched_span_encoder`), and held until `release_bulk_span_encoder`
    /// or close. A bulk load that fails returns `None`, is logged, and is not
    /// cached, so the next cycle tries again; a lane-fatal load error
    /// (`DeadlineExceeded`, `ModelDead`) instead turns the lane off with the
    /// step `bulk lane load`. `None` too when no recall encoder is registered
    /// (the lane is off) and while the lane is dead for this open.
    pub fn span_encoder_for_lane(
        &self,
        handle: &EstateHandle,
        lane: crate::encoder_compute_units::EncoderLane,
    ) -> Option<Arc<dyn SpanEncoder>> {
        if self.span_encoder_lane_dead_cause(handle).is_some() {
            return None;
        }
        let recall = self.span_encoders.get(handle)?;
        if lane == crate::encoder_compute_units::EncoderLane::Recall || self.encoder_compute_units.shares_one_encoder() {
            return Some(Arc::clone(recall));
        }
        if let Some(bulk) = self.bulk_span_encoders.borrow().get(handle) {
            return Some(Arc::clone(bulk));
        }
        let spec = recall.spec().clone();
        let unit = self.encoder_compute_units.bulk;
        // The reason a failed load is logged with, or `None` for a lane-fatal
        // error, which turns the lane off (and writes its own line) instead.
        let failure = |e: corpus_kit::encoder::EncoderError| {
            if !crate::span_encoder_lane_fault::is_lane_fatal(&e) {
                return Some(format!("{e}"));
            }
            let cause = crate::span_encoder_lane_cause::span_encoder_lane_cause("bulk lane load", &e);
            self.turn_span_encoder_lane_off(handle, &spec, cause);
            None
        };
        let built: Result<Arc<dyn SpanEncoder>, Option<String>> = (|| {
            #[cfg(any(test, feature = "test-seams"))]
            if let Some(ref maker) = *self.test_bulk_span_encoder_maker.borrow() {
                return maker(&spec, unit).map_err(failure);
            }
            let dir = self.model_directory_resolver.model_dir_for(&spec.model_id)
                .ok_or_else(|| Some(format!("no model directory for {}", spec.model_id)))?;
            let batch = self.provisioned_encoder_batch(handle);
            let threads = corpus_kit::encoder::configured_encode_threads();
            let loaded = match &self.runtime_accounting_context {
                Some(context) => SpanEncoderFactory::make_with_batch_and_runtime_accounting(&spec, &dir, batch, threads, context, unit),
                None => SpanEncoderFactory::make_with_batch(&spec, &dir, batch, threads, unit),
            };
            loaded.map(Arc::from).map_err(failure)
        })();
        match built {
            Ok(encoder) => {
                let encoder = self.watched_span_encoder(handle, encoder);
                let placement = crate::encoder_placement::EncoderPlacementReport::from_placement(
                    crate::encoder_placement::EncoderPlacementKind::Span,
                    crate::encoder_compute_units::EncoderLane::Bulk,
                    spec.model_id.clone(),
                    unit,
                    encoder.compute_placement(),
                );
                eprintln!("{}", placement.serve_line(&handle.estate_uuid));
                self.bulk_span_encoders.borrow_mut().insert(*handle, Arc::clone(&encoder));
                Some(encoder)
            }
            Err(None) => None,
            Err(Some(reason)) => {
                eprintln!(
                    "mootx01 encoder: estate {} {} bulk lane on {} unavailable ({reason})",
                    uuid_to_str(&handle.estate_uuid),
                    spec.model_id,
                    unit.as_str()
                );
                None
            }
        }
    }
}
