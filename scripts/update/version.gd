extends RefCounted
## The version of this copy of the game: the one place the running game reads it from.
## tools/build_installer.ps1 -Version X.Y.Z writes the number into the copy it builds (never into this file).
## "dev" = a development copy: it never looks for updates and never changes itself.

const VERSION := "dev"
