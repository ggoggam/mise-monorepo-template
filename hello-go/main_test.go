package main

import "testing"

func TestGreet(t *testing.T) {
	for _, tc := range []struct {
		name string
		in   string
		want string
	}{
		{"empty defaults to world", "", "hello, world"},
		{"uses the given name", "monorepo", "hello, monorepo"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := Greet(tc.in); got != tc.want {
				t.Errorf("Greet(%q) = %q, want %q", tc.in, got, tc.want)
			}
		})
	}
}
