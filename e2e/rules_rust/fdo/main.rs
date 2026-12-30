// Exercise a profiled C dependency through a Rust executable.
extern "C" {
    fn native_value() -> i32;
}

fn main() {
    assert_eq!(unsafe { native_value() }, 42);
}
