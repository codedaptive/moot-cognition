pub(crate) fn vendored_define(relative_path: &str, macro_name: &str) -> String {
    let path = format!(
        "{}/../../../libs/SQLCipher/Sources/SQLCipher/{relative_path}",
        env!("CARGO_MANIFEST_DIR")
    );
    let source = std::fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("cannot read {path} for {macro_name}: {error}"));
    source
        .lines()
        .find_map(|line| match line.split_whitespace().collect::<Vec<_>>()[..] {
            ["#define", name, value] if name == macro_name => {
                Some(value.trim_matches('"').to_string())
            }
            _ => None,
        })
        .filter(|value| !value.is_empty())
        .unwrap_or_else(|| panic!("{path} has no `#define {macro_name} <value>` line with a value"))
}
