//! Settings keys read by the server, declared once. The derive adds one const per field.

use quarry_macros::SettingsKeys;

#[allow(dead_code)]
#[derive(SettingsKeys)]
pub struct SettingKeys {
    #[settings(key = "app.title")]
    pub app_title: String,
    #[settings(key = "ui.widgets.default")]
    pub widgets_default: String,
    #[settings(key = "feature.flags")]
    pub feature_flags: String,
    #[settings(key = "fees.weekend_days")]
    pub weekend_days: String,
}
