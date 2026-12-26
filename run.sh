#!/bin/bash
# run.sh <build|storm|measure>: from the app's folder
set -u
B=com.example.opencfmoto
build() {
  xcodebuild -project OpenCfMoto.xcodeproj -scheme OpenCfMoto -configuration Debug -destination "platform=iOS Simulator,id=$U" \
    -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build 2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)" | sed 's/^/MAP /'
  xcrun simctl bootstatus "$U" -b > /dev/null; xcrun simctl install "$U" build/dd/Build/Products/Debug-iphonesimulator/OpenCfMoto.app
}
D=(-demo -demoSeed -demoFuel ok -AppleLanguages "(es)" -AppleLocale es_ES)
go() { n=$1; w=$2; shift 2; pid=$(xcrun simctl launch --terminate-running-process --stdout="$PWD/$n.out" --stderr="$PWD/$n.err" "$U" $B "${D[@]}" "$@" | sed 's/.*: //'); sleep "$w"; kill -0 "$pid" 2>/dev/null && alive=yes || alive=no; }
case $1 in
build) build ;;
storm) dead=0; cyc=0; go warm 8
  for i in $(seq 1 45); do for m in homefailed homejoining; do go s 4 -uiScreen $m; [ $alive = no ] && dead=$((dead+1)); [ "$(grep -c 'AttributeGraph: cycle' s.err)" -gt 0 ] && cyc=$((cyc+1)); done; done
  echo "MAP == $2: $dead of 90 launches closed by themselves, $cyc with cycle warnings" ;;
measure) go warm 8
  for m in homeready homefailed homejoining homelinked homewaiting homemirroring homedestination hometoday homeriding homeguided homepaused homearrived; do go m 11 -uiScreen $m; echo "MAP == $m alive=$alive"; grep "^MAP" m.out; done
  for f in low reserve aged; do D[3]=$f; go m 8; echo "MAP == fuel $f alive=$alive"; grep "^MAP" m.out; done
  D[3]=ok; go m 8 -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL -uiScreen homedestination; echo "MAP == destination, large type alive=$alive"; grep "^MAP" m.out ;;
esac
