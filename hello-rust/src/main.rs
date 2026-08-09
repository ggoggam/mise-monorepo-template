//! A placeholder project demonstrating the per-project layout: its own
//! mise.toml, its own pre-commit config, its own entry in the catalog.

fn greet(name: &str) -> String {
    let name = if name.is_empty() { "world" } else { name };
    format!("hello, {name}")
}

fn main() {
    println!("{}", greet(""));
}

#[cfg(test)]
mod tests {
    use super::greet;

    #[test]
    fn empty_defaults_to_world() {
        assert_eq!(greet(""), "hello, world");
    }

    #[test]
    fn uses_the_given_name() {
        assert_eq!(greet("monorepo"), "hello, monorepo");
    }
}
