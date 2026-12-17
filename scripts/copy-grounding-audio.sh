#!/bin/sh
set -eu

# The Grounding chapters are someone else's recording, kept out of git and out of Release/App Store archives until
# the app has the rights to them. A Debug build on this Mac carries them when GoHealth/GroundingAudio has them.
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
for number in 01 02 03 04 05 06 07 08 09; do
    name="grounding-${number}.m4a"
    if [ -f "${source_path}/${name}" ]; then
        /bin/cat "${source_path}/${name}" > "${destination_path}/${name}"
    fi
done
