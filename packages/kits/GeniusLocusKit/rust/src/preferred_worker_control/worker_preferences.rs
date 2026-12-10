// preferred_worker_control/worker_preferences.rs — the EstateCoordinator feature and device-execution
// preference reads and writes over the preferences table.

use crate::{coordinator::EstateCoordinator, handle::EstateHandle};
use crate::estate_preference_table::EstateSettingKeys;
use crate::preferred_worker::{DeviceExecutionPreference, FeaturePreference};

impl EstateCoordinator {
    /// The task's feature preference from the preferences table's
    /// `feature_preference.<taskId>` row; `FeaturePreference::absent` when the
    /// row is absent.
    pub fn feature_preference(&self,handle:&EstateHandle,task_id:&str)->Result<FeaturePreference,String> {
        self.worker_preference_table(handle)?.setting(&format!("{}{task_id}",EstateSettingKeys::FEATURE_PREFERENCE_PREFIX))
            .map_err(|e|format!("{e:?}"))?.map(|raw|serde_json::from_str(&raw)).transpose()
            .map_err(|e|e.to_string()).map(|value|value.unwrap_or_else(||FeaturePreference::absent(task_id)))
    }
    /// Every stored feature and device-execution preference row, with the
    /// absent defaults filled in for the two known tasks.
    pub fn worker_preferences(&self,handle:&EstateHandle)->Result<std::collections::BTreeMap<String,String>,String> {
        let table=self.worker_preference_table(handle)?;
        let mut values=table.settings(EstateSettingKeys::FEATURE_PREFERENCE_PREFIX).map_err(|e|format!("{e:?}"))?;
        values.extend(table.settings(EstateSettingKeys::DEVICE_EXECUTION_PREFIX).map_err(|e|format!("{e:?}"))?);
        for task in ["fact-extraction","lattice-score"] {
            values.entry(format!("feature_preference.{task}")).or_insert(serde_json::to_string(&FeaturePreference::absent(task)).map_err(|e|e.to_string())?);
            if let Some(config)=self.preferred_worker_configurations.get(handle) {
                values.entry(format!("device_execution.{}.{task}",config.local_device_id)).or_insert(
                    serde_json::to_string(&DeviceExecutionPreference::automatic(&config.local_device_id,task,config.resource_class)).map_err(|e|e.to_string())?);
            }
        }
        Ok(values)
    }
    pub fn worker_preference_json(&self,handle:&EstateHandle,key:&str)->Result<Option<String>,String> {
        if !key.starts_with("feature_preference.") && !key.starts_with("device_execution.") {return Err("unknown worker preference".into());}
        self.worker_preference_table(handle)?.setting(key).map_err(|e|format!("{e:?}"))
    }
    /// Validate a preferred-worker preference's JSON against its key and
    /// store it; `now_ms` stamps the row.
    pub fn set_worker_preference_json(&self,handle:&EstateHandle,key:&str,value:&str,now_ms:i64)->Result<(),String> {
        if key.starts_with("feature_preference.") {
            let preference:FeaturePreference=serde_json::from_str(value).map_err(|e|e.to_string())?;
            if key!=format!("feature_preference.{}",preference.task_id) {return Err("preference identity mismatch".into());}
            self.set_feature_preference(handle,&preference,now_ms)
        } else if key.starts_with("device_execution.") {
            let preference:DeviceExecutionPreference=serde_json::from_str(value).map_err(|e|e.to_string())?;
            if key!=format!("device_execution.{}.{}",preference.device_id,preference.task_id) {return Err("preference identity mismatch".into());}
            self.set_device_execution_preference(handle,&preference,now_ms)
        } else {Err("unknown worker preference".into())}
    }
    /// Store a feature preference in the preferences table's
    /// `feature_preference.<taskId>` row; `now_ms` stamps it.
    pub fn set_feature_preference(&self,handle:&EstateHandle,preference:&FeaturePreference,now_ms:i64)->Result<(),String> {
        if preference.task_id.is_empty() {return Err("empty task".into());}
        preference.upgrade_policy.validate(&preference.task_id,&uuid::Uuid::from_bytes(handle.estate_uuid).to_string())?;
        self.worker_preference_table(handle)?.set_setting(
            &format!("{}{}",EstateSettingKeys::FEATURE_PREFERENCE_PREFIX,preference.task_id),&serde_json::to_string(preference).map_err(|e|e.to_string())?,now_ms).map_err(|e|e.to_string())?;
        self.duty_batch_ran(handle,crate::brain::duty_queue::DutyKind::FactExtraction);
        self.duty_batch_ran(handle,crate::brain::duty_queue::DutyKind::LatticeScore); Ok(())
    }
    /// Store a device-execution preference in the preferences table's
    /// `device_execution.<deviceId>.<taskId>` row; `now_ms` stamps it.
    pub fn set_device_execution_preference(&self,handle:&EstateHandle,preference:&DeviceExecutionPreference,now_ms:i64)->Result<(),String> {
        if preference.device_id.is_empty() || preference.task_id.is_empty() || !(0..=30*86_400_000).contains(&preference.remote_wait_millis) {return Err("invalid device preference".into());}
        self.worker_preference_table(handle)?.set_setting(
            &format!("{}{}.{}",EstateSettingKeys::DEVICE_EXECUTION_PREFIX,preference.device_id,preference.task_id),&serde_json::to_string(preference).map_err(|e|e.to_string())?,now_ms).map_err(|e|e.to_string())
    }
    /// The preferences table of `handle`; a stale handle fails as every
    /// preferred-worker control's estate lookup does.
    pub(super) fn worker_preference_table(&self,handle:&EstateHandle)->Result<crate::estate_preference_table::EstatePreferenceTable,String> {
        self.estate_for_verb(handle).map_err(|e|format!("{e:?}"))?;
        self.preference_table(handle).map_err(|e|format!("{e:?}"))
    }
}
