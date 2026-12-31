#!/bin/bash
# INGENIUM  |  Copyright (c) 2026 Yannie D. Forest. All rights reserved.
# NO LICENCE IS GRANTED. See LICENCE.txt.
#
# Puts finished apps on the repository's Releases page, under the one release
# "<app name> (latest build)", replacing the older copies of the same files.
#   tools/publish_release.sh <file> <name on the Releases page> [<file> <name> ...]
# The app's name comes from APP_NAME (the workflows read it from app.json).
set -euo pipefail
if [ $# -lt 2 ] || [ $(($# % 2)) -ne 0 ]; then
  echo "usage: publish_release.sh <file> <name> [<file> <name> ...]" >&2
  exit 2
fi
TAG="latest"
APP="${APP_NAME:-Ingenium}"
# 8.27: the phones' and tablets' workflows name their platform in INGENIUM_PLATFORM (the computers' pass it as the first argument); without
# this line the step that keeps each version (set -u) stopped here after the files were published, and the run was marked failed
PLATFORM="${PLATFORM:-${INGENIUM_PLATFORM:-this device}}"
# 28 December 2026: its name carries the version and the day of this build, so the newest build is seen as the newest at once.
_VF="${INGENIUM_VERSION:-${INGENIUM_BUILD:-}}"
_V=""; [ -z "$_VF" ] || _V=" $(printf '%s' "$_VF" | cut -d. -f1-2)"
_DAY="$(( 10#$(date -u +%d) )) $(LC_ALL=C date -u +%B) $(date -u +%Y)"
# 29 December 2026 (her rule: the newest build of each device is named "<App> <version> for <device> (<date>)"): the name says
# which device this build is for; once both workflows have published, it names both (below, before the notes are written).
TITLE="$APP$_V for $PLATFORM (latest build, $_DAY)"
NOTES_FILE="$RUNNER_TEMP/notes.md"
# 6.8: every branch publishes to this one release, so a build never replaces a newer one of the same platform: an older
# branch's build (its version is lower) is kept with its own run only. (The Forge's Fire APK was replaced so, 25 October 2026.)
HAVE="$(gh release view "$TAG" --json body --jq .body 2>/dev/null | grep -F "(${INGENIUM_PLATFORM:-?})" | sed -n 's/^\* Build \*\*\([^*]*\)\*\*.*/\1/p' | head -n 1 || true)"
# 6.9.1: a build number is <version>.<day>.<run>, and the version may have two parts (6.9) or three (6.9.1); to compare two
# builds, a two-part version is given a third part of 0, so 6.9.1.20261031.66 is seen as newer than 6.9.20261030.64.
norm_build() { printf '%s' "$1" | sed -E 's/^([0-9]+\.[0-9]+)\.([0-9]{8}\.[0-9]+)$/\1.0.\2/'; }
if [ -n "$HAVE" ] && [ -n "${INGENIUM_BUILD:-}" ] && [ "$HAVE" != "${INGENIUM_BUILD:-}" ] && [ "$(printf '%s\n%s\n' "$(norm_build "$HAVE")" "$(norm_build "${INGENIUM_BUILD:-}")" | sort -V | tail -n 1)" = "$(norm_build "$HAVE")" ]; then
  echo "::warning::The Releases page already has build $HAVE for ${INGENIUM_PLATFORM:-this platform}, newer than this build (${INGENIUM_BUILD:-}). It stays there; this build is kept with its run only."
  exit 0
fi

# move the tag to this build, then make sure the release exists
git tag -f "$TAG" "$GITHUB_SHA"
pushed=0; for i in 1 2 3; do if git push -f origin "refs/tags/$TAG"; then pushed=1; break; fi; sleep $((i * 10)); done   # 7.40: tried again
if [ "$pushed" != 1 ]; then
  echo "(the tag could not be moved, so the release stays where it is; the files are still replaced)"
  git tag -d "$TAG" > /dev/null 2>&1 || true
fi
if ! gh release view "$TAG" > /dev/null 2>&1; then
  gh release create "$TAG" --title "$TITLE" --notes "Building..." --latest \
    || { git fetch -q origin "refs/tags/$TAG:refs/tags/$TAG" 2>/dev/null || true; gh release view "$TAG" > /dev/null 2>&1; } \
    || { echo "::error::the release '$TAG' could not be made"; exit 1; }
fi
echo "### Published to Releases" >> "$GITHUB_STEP_SUMMARY"
# R74, as the computers' copy has it (28 December 2026 here): files this build no longer makes (OBSOLETE, names separated by spaces) are
# taken off the release, so an old copy is never mistaken for a new one. The iPhone app with its model inside passed the 2 GB the
# Releases page takes in 8.56; from then on its copy of 18 December stayed on the page, marked Start here, beside the new builds.
for gone in ${OBSOLETE:-}; do
  if gh release delete-asset "$TAG" "$gone" -y > /dev/null 2>&1; then echo "* Removed the retired file $gone" >> "$GITHUB_STEP_SUMMARY"; fi
done
THIS_RUN=""
KEPT=""
while [ $# -gt 0 ]; do
  FILE="$1"; NAME="$2"; shift 2
  cp "$FILE" "$RUNNER_TEMP/$NAME"
  ok=0
  for i in 1 2 3 4; do
    if gh release upload "$TAG" "$RUNNER_TEMP/$NAME" --clobber; then ok=1; break; fi
    echo "upload attempt $i failed; trying again"; sleep $((i * 20))
  done
  [ "$ok" = 1 ] || { echo "::error::$NAME could not be uploaded"; exit 1; }
  KEPT="$KEPT$FILE"$'\n'
  THIS_RUN="$THIS_RUN$NAME"$'\n'
  URL="https://github.com/${GITHUB_REPOSITORY}/releases/latest/download/${NAME}"
  echo "Published: $URL"
  echo "* [$NAME]($URL)" >> "$GITHUB_STEP_SUMMARY"
done

# each workflow's build number (INGENIUM_BUILD, INGENIUM_PLATFORM), kept for the other workflow too
PREV="$(gh release view "$TAG" --json body --jq .body 2>/dev/null || true)"
BUILDS="$(printf '%s\n' "$PREV" | grep '^\* Build ' | grep -v -F "(${INGENIUM_PLATFORM:-?})" || true)"
if [ -n "${INGENIUM_BUILD:-}" ]; then
  BUILDS="$(printf '%s\n%s\n' "$BUILDS" "* Build **${INGENIUM_BUILD}** (${INGENIUM_PLATFORM:-?}), from \`${GITHUB_SHA:0:7}\`" | sed '/^$/d' | sort)"
fi
# 29 December 2026: the release holds the build of each workflow (Fire and Android, iPhone and iPad), so its name gives each device
# with its own build's version, this build's first: "Ingenium 9.06 for Fire and Android, and for iPhone and iPad (latest build, ...)",
# or "..., and 9.05 for iPhone and iPad" while the other device's newest build is older. Until 9.05 it named no device.
_T="$APP$_V for $PLATFORM"
while IFS= read -r b; do
  bp="$(printf '%s' "$b" | sed -n 's/^\* Build \*\*[^*]*\*\* (\([^)]*\)).*/\1/p')"
  bv="$(printf '%s' "$b" | sed -n 's/^\* Build \*\*\([^*]*\)\*\*.*/\1/p' | cut -d. -f1-2)"
  [ -n "$bp" ] && [ "$bp" != "$PLATFORM" ] && [ "$bp" != "?" ] || continue
  if [ " $bv" = "$_V" ] || [ -z "$bv" ]; then _T="$_T, and for $bp"; else _T="$_T, and $bv for $bp"; fi
done <<< "$BUILDS"
TITLE="$_T (latest build, $_DAY)"
# the description lists every file the release now holds (this build's and the other workflow's)
ALL="$( (gh release view "$TAG" --json assets --jq '.assets[].name' 2>/dev/null || true; printf '%s' "$THIS_RUN") | sed '/^$/d' | sort -u)"
# 9.12: the Full, Gift and Demo editions' files come after Ingenium's own, so the files to start with stay at the top
ALL="$(printf '%s\n' "$ALL" | grep -v -E -- '-(Full|Gift|Demo)-' || true; printf '%s\n' "$ALL" | grep -E -- '-(Full|Gift|Demo)-' || true)"
# 9.12: Ingenium's own whole app only, not an edition's (Ingenium-Full-iPhone-iPad-unsigned.ipa ends the same way)
FULL_IPA=0; grep -q -E -- "^[A-Za-z0-9._]+-iPhone-iPad-unsigned\.ipa$" <<< "$(grep -v -E -- '-(Full|Gift|Demo)-' <<< "$ALL" || true)" && FULL_IPA=1
{
  echo "$APP, built from \`${GITHUB_SHA:0:7}\` on branch \`${GITHUB_REF_NAME}\`."
  echo
  if [ -n "$BUILDS" ]; then
    echo "The build number each app shows in About:"
    echo
    printf '%s\n' "$BUILDS"
    echo
  fi
  echo "| File | For | How to install |"
  echo "| --- | --- | --- |"
  while IFS= read -r n; do
    [ -n "$n" ] || continue
    case "$n" in
      # 9.12: the Full, Gift and Demo editions, each an app of its own (her words, 30 December 2026: "I want Ingenium's Full, Gift
      # adn Demo editions to be made for all of my devices and not just the Windows laptop")
      *-Full-Android-Fire.apk) echo "| $n | **Ingenium Full**, the full edition, for Fire tablets and Android: Ingenium itself (the same app, signed with the same key), so installed over the master edition it replaces it, keeps its work and asks once to bring it in. Without the built-in models. | Open it on the tablet and tap Install (allow \"Apps from Unknown Sources\" once). Then open the Models page and tap Install both. |" ;;
      *-Gift-Android-Fire.apk) echo "| $n | **Ingenium Gift**, the edition for friends and family, for Fire tablets and Android: an app of its own with its own data, beside any other. Without the built-in models. | Open it on the tablet and tap Install (allow \"Apps from Unknown Sources\" once). Then open the Models page and tap Install both. |" ;;
      *-Demo-Android-Fire.apk) echo "| $n | **Ingenium Demo**, the demonstration edition, for Fire tablets and Android: an app of its own with its own data. Without the built-in models. | Open it on the tablet and tap Install (allow \"Apps from Unknown Sources\" once). Then open the Models page and tap Install both. |" ;;
      *-Full-iPhone-iPad-unsigned.ipa) echo "| $n | **Ingenium Full**, the full edition, for iPhone and iPad: Ingenium itself (the same app id), so installed with the same tool and Apple ID it replaces the master edition and keeps its work. Without the built-in model. | Install from a computer with Sideloadly or AltStore, signing in with your Apple ID. Then open the Models page and install the two models there. |" ;;
      *-Gift-iPhone-iPad-unsigned.ipa) echo "| $n | **Ingenium Gift**, the edition for friends and family, for iPhone and iPad: an app of its own with its own data. Without the built-in model. | Install from a computer with Sideloadly or AltStore, signing in with your Apple ID. Then open the Models page and install the two models there. |" ;;
      *-Demo-iPhone-iPad-unsigned.ipa) echo "| $n | **Ingenium Demo**, the demonstration edition, for iPhone and iPad: an app of its own with its own data. Without the built-in model. | Install from a computer with Sideloadly or AltStore, signing in with your Apple ID. Then open the Models page and install the two models there. |" ;;
      *-Android-Fire-no-model.apk) echo "| $n | The same Android app without the built-in models (57 MB) | If the full app will not install (it needs about 3 GB free on the tablet's own storage while installing), install this one, open the Models page and tap Install both: the same two models come into the app, checked by fingerprint. Over the full app, it frees the built-in models' space; the models you added stay. |" ;;
      *-Android-Fire.apk) echo "| **$n** | Fire tablets and Android phones and tablets | Open it on the tablet and tap Install (allow \"Apps from Unknown Sources\" once). |" ;;
      *-iPhone-iPad-no-model-unsigned.ipa) if [ "$FULL_IPA" = 1 ]; then echo "| $n | The same iPhone and iPad app without the built-in model | Optional. Install it with the same tool and Apple ID, over the full app. |"; else echo "| **$n** | **Start here** for iPhone and iPad: the app without its built-in model (with the model inside, it is over the 2 GB this page takes) | Install from a computer with Sideloadly or AltStore, signing in with your Apple ID. Then open the Models page and install the two models there. |"; fi ;;
      *-iPhone-iPad-unsigned.ipa) echo "| **$n** | iPhone and iPad | Install from a computer with Sideloadly or AltStore, signing in with your Apple ID. |" ;;
      *) echo "| $n | | |" ;;
    esac
  done <<< "$ALL"
  echo
  echo "Each app works with no connection. The full steps are in INSTALL_MOBILE.md in the repository."
} > "$NOTES_FILE"
# 7.40: GitHub's network can drop for a moment (7.39's Intel job: "Could not resolve host: github.com", then an i/o timeout on this
# last call, after both files were uploaded). Tried again with a pause; if it still fails, the files are published and only the notes
# wait for the next build, so the build is not marked failed for it.
ok=0
for i in 1 2 3 4; do
  if gh release edit "$TAG" --title "$TITLE" --notes-file "$NOTES_FILE" --latest; then ok=1; break; fi
  echo "the release notes could not be written (attempt $i); trying again"; sleep $((i * 15))
done
[ "$ok" = 1 ] || echo "::warning::The files are published, but the release notes could not be updated (GitHub did not answer). The next build writes them."

# 28 December 2026: the owner could not find the newest builds on GitHub ("the Ingenium new builds are still not on GitHub"). GitHub
# shows a release under the day it was first published: this one read 13 October for ten weeks, on the Releases page and on the
# repository's front page, while its files were replaced at every build. The first build of each day publishes it again (a draft for a
# moment, then published and marked the latest, as before), so the day shown is the newest build's. The links to its files
# (releases/download/latest/...) stay the same; for that moment they answer "not found".
RID="$(gh api "repos/$GITHUB_REPOSITORY/releases/tags/$TAG" --jq .id 2>/dev/null || true)"
PUB="$(gh api "repos/$GITHUB_REPOSITORY/releases/tags/$TAG" --jq .published_at 2>/dev/null || true)"
if [ -n "$RID" ] && [ "${PUB:0:10}" != "$(date -u +%Y-%m-%d)" ]; then
  if gh api -X PATCH "repos/$GITHUB_REPOSITORY/releases/$RID" -F draft=true > /dev/null 2>&1; then
    back=0
    for i in 1 2 3 4 5 6; do
      if gh api -X PATCH "repos/$GITHUB_REPOSITORY/releases/$RID" -F draft=false -f make_latest=true > /dev/null 2>&1; then back=1; break; fi
      echo "the release could not be published again (attempt $i); trying again"; sleep $((i * 5))
    done
    if [ "$back" = 1 ]; then
      echo "* The release \"$TITLE\" is shown under today's date" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
    else
      echo "::error::The release '$TAG' was left as a draft: on the Releases page, open it and press Publish release"; exit 1
    fi
  fi
fi

# 1 December 2026: each build is also kept under its own version. The one release "(latest build)" was the only one, and every build
# replaced its files, so an older build could no longer be had: installing "3.11" or "8.21" again gave the newest build. Now each version
# has a release of its own (tagged v<version>, such as v3.13), its files kept; it is never marked the latest, so the links to the latest
# build stay as they are.
VFULL="${INGENIUM_VERSION:-${INGENIUM_BUILD:-}}"
if [ -n "$VFULL" ] && [ -n "${KEPT:-}" ]; then
  VER="$(printf '%s' "$VFULL" | cut -d. -f1-2)"
  VTAG="v$VER"
  if ! gh release view "$VTAG" > /dev/null 2>&1; then
    gh release create "$VTAG" --target "$GITHUB_SHA" --title "$APP $VER for $PLATFORM" --latest=false \
      --notes "$APP $VER for $PLATFORM, built from \`${GITHUB_SHA:0:7}\`. These files stay here: install them to have $VER again. The newest build is always under \"$APP for $PLATFORM (latest build)\"." \
      || { sleep 10; gh release view "$VTAG" > /dev/null 2>&1; } || echo "::warning::the release $VTAG could not be made"
  fi
  if gh release view "$VTAG" > /dev/null 2>&1; then
    # 25 December 2026: this repository's two workflows (Fire and Android; iPhone and iPad) keep their files under the same version,
    # and its page was named for whichever made it first (v8.87 "for iPhone and iPad" held the Fire and Android apps too); the
    # other platform is now added to the name
    NOWT="$(gh release view "$VTAG" --json name --jq .name 2>/dev/null || true)"
    case "$NOWT" in
      ""|*"$PLATFORM"*) ;;
      *) gh release edit "$VTAG" --title "$NOWT, and for $PLATFORM" > /dev/null 2>&1 || echo "::warning::the name of $VTAG could not be changed" ;;
    esac
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      for i in 1 2 3; do gh release upload "$VTAG" "$f" --clobber && break; echo "upload to $VTAG, attempt $i failed"; sleep $((i * 15)); done
    done <<< "$KEPT"
    echo "* Kept as version $VER: https://github.com/${GITHUB_REPOSITORY}/releases/tag/$VTAG" >> "$GITHUB_STEP_SUMMARY"
  fi
fi
