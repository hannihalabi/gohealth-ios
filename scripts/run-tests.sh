#!/bin/sh
# Compiles and runs every test in Tests/ with swiftc. Run from the repository root:
#   scripts/run-tests.sh [path to gohealth-backend]   (default ../gohealth-backend)
# The backend contract test needs a gohealth-backend checkout; the bundled imaging test needs the
# gitignored GoHealth/RadiologyDemo folder and is skipped without it.
set -eu
# The app and its tests assume Swedish time, as on the patients' phones; CI machines run in UTC.
export TZ="${TZ:-Europe/Stockholm}"
backend="${1:-../gohealth-backend}"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
failed=0
run() {
    name="$1"; shift
    echo "== $name"
    if swiftc -parse-as-library "$@" -o "$out/$name" && "$out/$name" $RUN_ARGS; then :; else failed=1; echo "FAILED: $name"; fi
}
RUN_ARGS=""
run app-versions GoHealth/AppVersions.swift Tests/AppVersionsTests.swift
run balance GoHealth/Balance.swift GoHealth/PulseMinutes.swift GoHealth/RecoveryGoals.swift Tests/BalanceTests.swift
run garmin-steps GoHealth/GarminSteps.swift Tests/GarminStepsTests.swift
run glucose GoHealth/Nutrition.swift GoHealth/NutritionSamples.swift GoHealth/Glucose.swift GoHealth/GlucoseSamples.swift GoHealth/Supplement.swift Tests/GlucoseTests.swift
run nutrition GoHealth/Nutrition.swift GoHealth/NutritionSamples.swift Tests/NutritionTests.swift
run sleep-nights GoHealth/SleepNights.swift Tests/SleepNightsTests.swift
run sleep-stages GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/SleepYear.swift Tests/SleepStagesTests.swift
run spirometry GoHealth/Spirometry.swift Tests/SpirometryTests.swift
run training GoHealth/Training.swift Tests/TrainingTests.swift
run home-training -O GoHealth/HomeTraining.swift Tests/HomeTrainingTests.swift
run leme GoHealth/Leme.swift Tests/LemeTests.swift
run daily-log GoHealth/DailyLog.swift Tests/DailyLogTests.swift
run pulse-minutes GoHealth/PulseMinutes.swift Tests/PulseMinutesTests.swift
run resting-pulse -O GoHealth/PulseMinutes.swift GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/RestingPulse.swift Tests/RestingPulseTests.swift
run meal-nights GoHealth/Nutrition.swift GoHealth/NutritionSamples.swift GoHealth/PulseMinutes.swift GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/RestingPulse.swift GoHealth/MealNights.swift Tests/MealNightsTests.swift
run recovery-goals GoHealth/PulseMinutes.swift GoHealth/RecoveryGoals.swift Tests/RecoveryGoalsTests.swift
run grounding GoHealth/PulseMinutes.swift GoHealth/RecoveryGoals.swift GoHealth/GroundingPulse.swift GoHealth/QuietRoom.swift Tests/GroundingTests.swift
run brain-model -O GoHealth/HologramCamera.swift GoHealth/BrainModel.swift Tests/BrainModelTests.swift
run heart-model -O GoHealth/HologramCamera.swift GoHealth/BrainModel.swift GoHealth/HeartModel.swift scripts/HeartShape.swift Tests/HeartModelTests.swift
run listener-model -O GoHealth/HologramCamera.swift GoHealth/BrainModel.swift GoHealth/ListenerModel.swift Tests/ListenerModelTests.swift
run rem-sleep GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/RemSleep.swift Tests/RemSleepTests.swift
run journeys -DDEBUG -O GoHealth/Journeys.swift GoHealth/RouteDemo.swift Tests/JourneysTests.swift
run sleep-model -O GoHealth/HologramCamera.swift GoHealth/BrainModel.swift GoHealth/ListenerModel.swift GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/SleepModel.swift Tests/SleepModelTests.swift
run recovery-measures -O GoHealth/HologramCamera.swift GoHealth/BrainModel.swift GoHealth/ListenerModel.swift GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/SleepModel.swift GoHealth/RemSleep.swift GoHealth/PulseMinutes.swift GoHealth/RecoveryGoals.swift GoHealth/RecoveryMeasures.swift Tests/RecoveryMeasuresTests.swift
run frame-buffer -O GoHealth/ImagingFrameBuffer.swift Tests/ImagingFrameBufferTests.swift
run playback -O GoHealth/ImagingFrameBuffer.swift GoHealth/RadiologyPlayback.swift Tests/RadiologyPlaybackTests.swift
run sync-outbox GoHealth/ClinicalSyncOutbox.swift Tests/ClinicalSyncOutboxTests.swift
run image-archive GoHealth/ClinicalImageArchive.swift GoHealth/ImagingFrameBuffer.swift Tests/ClinicalImageArchiveTests.swift
RUN_ARGS="$backend"
run leme-timeline GoHealth/Nutrition.swift GoHealth/NutritionSamples.swift GoHealth/PulseMinutes.swift GoHealth/SleepNights.swift GoHealth/SleepStages.swift GoHealth/RestingPulse.swift GoHealth/MealNights.swift GoHealth/Leme.swift GoHealth/LemeTimeline.swift Tests/LemeTimelineTests.swift
run backend-contract GoHealth/BackendContract.swift GoHealth/ClinicalSyncOutbox.swift GoHealth/Nutrition.swift GoHealth/NutritionSamples.swift GoHealth/HealthAnalysis.swift GoHealth/Leme.swift Tests/BackendContractTests.swift
if [ -f GoHealth/RadiologyDemo/manifest.json ]; then
    RUN_ARGS="GoHealth/RadiologyDemo"
    run bundled-imaging-demo GoHealth/BundledImagingDemo.swift GoHealth/ImagingFrameBuffer.swift Tests/BundledImagingDemoTests.swift
else
    echo "== bundled-imaging-demo skipped: GoHealth/RadiologyDemo is not in git"
fi
[ "$failed" = 0 ] && echo "All iOS tests passed." || { echo "Some iOS tests failed."; exit 1; }
