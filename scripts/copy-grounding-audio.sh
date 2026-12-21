#!/bin/sh
set -eu

# The Grounding chapters and the white noise are someone else's recordings, kept out of git and out of Release/App
# Store archives until the app has the rights to them. A Debug build on this Mac carries them when
# GoHealth/GroundingAudio has them.
if [ "${CONFIGURATION}" != "Debug" ]; then
    exit 0
fi

source_path="${SRCROOT}/GoHealth/GroundingAudio"
destination_path="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/GroundingAudio"
if [ ! -f "${source_path}/grounding-01.m4a" ]; then
    echo "warning: GoHealth/GroundingAudio is missing; the Debug build has no Grounding chapters."
    exit 0
fi

# Write only the declared output files (see copy-radiology-demo.sh).
/bin/mkdir -p "${destination_path}"
for sound in grounding-01 grounding-02 grounding-03 grounding-04 grounding-05 grounding-06 grounding-07 grounding-08 \
    grounding-09 white-noise; do
    name="${sound}.m4a"
    if [ -f "${source_path}/${name}" ]; then
        /bin/cat "${source_path}/${name}" > "${destination_path}/${name}"
    fi
done
