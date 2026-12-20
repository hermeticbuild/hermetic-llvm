#[test]
fn loads_native_library_for_its_constructor() {
    assert_eq!(std::env::var("NATIVE_PLUGIN_LOADED").as_deref(), Ok("yes"));
}
