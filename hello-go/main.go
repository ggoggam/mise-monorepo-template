// Command hello is a placeholder project demonstrating the per-project layout:
// its own mise.toml, its own pre-commit config, its own entry in the catalog.
package main

import "fmt"

func Greet(name string) string {
	if name == "" {
		name = "world"
	}
	return fmt.Sprintf("hello, %s", name)
}

func main() {
	fmt.Println(Greet(""))
}
