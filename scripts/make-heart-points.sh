#!/bin/sh
# Writes GoHealth/HeartPoints.bin, the points of Aktivitet's heart and lungs, from the shapes in scripts/HeartShape.swift.
# Run from the repository root after a change there, and then scripts/run-tests.sh.
set -eu
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'END'
import Foundation
let model = HeartShape.model()
try model.data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
for (kind, points) in model.points.sorted(by: { $0.key.rawValue < $1.key.rawValue }) { print("\(kind): \(points.count)") }
END
swiftc -O GoHealth/HologramCamera.swift GoHealth/BrainModel.swift GoHealth/HeartModel.swift scripts/HeartShape.swift "$out/main.swift" -o "$out/make"
"$out/make" GoHealth/HeartPoints.bin
