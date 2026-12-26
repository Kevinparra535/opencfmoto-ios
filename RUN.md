# OpenCfMoto iOS — CI e2e run

- commit: `5d8b9e8cee89c915a82bbdc223bfba9d8bcaca11` (main)
- run: https://github.com/Kevinparra535/opencfmoto-ios/actions/runs/51887883818
- date: 2026-12-26T03:05:08Z
- Xcode: Xcode 16.4 Build version 16F6; macOS 15.8.3
- simulator: iPhone 16, iOS 26.2 (`06AAB959-2B6C-4DF0-98E2-359877513300`)
- app: `com.example.opencfmoto` built Debug for the simulator with `CODE_SIGNING_ALLOWED=NO`

| step | seconds | status |
|---|---|---|
| prepare | 41 | ok |
| build | 413 | ok |
| install | 30 | ok |
| screenshots | 1178 | ok |
| ffmpeg | 0 | 0 |
| e2e cfdl16 | 75 | done |
| e2e cfdl26 | 70 | done |
| e2e reconnect | 59 | done |
| e2e stall | 47 | done |
| e2e touch | 37 | done |
| e2e music | 58 | done |
| e2e locked | 83 | done |
| e2e locked-cpu | 81 | done |

E2E results: cfdl16 PASS (required), cfdl26 PASS (required), music PASS (required), locked PASS, locked-cpu PASS, reconnect PASS, stall PASS, touch PASS

## Build: ok

## Screenshots (91)

[about](screens/about.png) [bike_dash_route](screens/bike_dash_route.png) [bike_dash_route_music](screens/bike_dash_route_music.png) [controls](screens/controls.png) [dash](screens/dash.png) [dash_landscape](screens/dash_landscape.png) [dash_music](screens/dash_music.png) [dash_route](screens/dash_route.png) [deck](screens/deck.png) [es_bike_dash_route](screens/es_bike_dash_route.png) [es_bike_dash_route_music](screens/es_bike_dash_route_music.png) [es_co_fuel_picker](screens/es_co_fuel_picker.png) [es_co_refuel](screens/es_co_refuel.png) [es_dash](screens/es_dash.png) [es_dash_music](screens/es_dash_music.png) [es_dash_route](screens/es_dash_route.png) [es_deck](screens/es_deck.png) [es_deck_music](screens/es_deck_music.png) [es_deck_places](screens/es_deck_places.png) [es_deck_preview](screens/es_deck_preview.png) [es_deck_ride](screens/es_deck_ride.png) [es_deck_route](screens/es_deck_route.png) [es_deck_stop](screens/es_deck_stop.png) [es_fuel](screens/es_fuel.png) [es_fuel_edit](screens/es_fuel_edit.png) [es_fuel_level](screens/es_fuel_level.png) [es_fuel_picker](screens/es_fuel_picker.png) [es_fuel_picker_ax](screens/es_fuel_picker_ax.png) [es_fuel_setup](screens/es_fuel_setup.png) [es_gpx_preview](screens/es_gpx_preview.png) [es_home](screens/es_home.png) [es_home_arrived](screens/es_home_arrived.png) [es_home_destination](screens/es_home_destination.png) [es_home_destination_ax](screens/es_home_destination_ax.png) [es_home_failed](screens/es_home_failed.png) [es_home_firsttime](screens/es_home_firsttime.png) [es_home_fuel_aged](screens/es_home_fuel_aged.png) [es_home_fuel_check](screens/es_home_fuel_check.png) [es_home_fuel_gap](screens/es_home_fuel_gap.png) [es_home_fuel_low](screens/es_home_fuel_low.png) [es_home_fuel_low_ax](screens/es_home_fuel_low_ax.png) [es_home_fuel_moving](screens/es_home_fuel_moving.png) [es_home_fuel_nogps](screens/es_home_fuel_nogps.png) [es_home_fuel_norefuel](screens/es_home_fuel_norefuel.png) [es_home_fuel_partial](screens/es_home_fuel_partial.png) [es_home_fuel_reserve](screens/es_home_fuel_reserve.png) [es_home_guided](screens/es_home_guided.png) [es_home_help](screens/es_home_help.png) [es_home_joining](screens/es_home_joining.png) [es_home_landscape](screens/es_home_landscape.png) [es_home_linked](screens/es_home_linked.png) [es_home_linked_ax](screens/es_home_linked_ax.png) [es_home_low](screens/es_home_low.png) [es_home_mirroring](screens/es_home_mirroring.png) [es_home_mode](screens/es_home_mode.png) [es_home_paused](screens/es_home_paused.png) [es_home_ready_ax](screens/es_home_ready_ax.png) [es_home_riding](screens/es_home_riding.png) [es_home_riding_ax](screens/es_home_riding_ax.png) [es_home_search](screens/es_home_search.png) [es_home_waiting](screens/es_home_waiting.png) [es_pocket_offer](screens/es_pocket_offer.png) [es_refuel](screens/es_refuel.png) [es_route_verdict](screens/es_route_verdict.png) [es_route_verdict_reserve](screens/es_route_verdict_reserve.png) [es_settings](screens/es_settings.png) [es_settings_music](screens/es_settings_music.png) [fuel](screens/fuel.png) [fuel_edit](screens/fuel_edit.png) [fuel_picker](screens/fuel_picker.png) [garage](screens/garage.png) [gpx_preview](screens/gpx_preview.png) [home](screens/home.png) [home_destination](screens/home_destination.png) [home_fuel_moving](screens/home_fuel_moving.png) [home_fuel_reserve](screens/home_fuel_reserve.png) [home_fuel_setup](screens/home_fuel_setup.png) [home_linked](screens/home_linked.png) [home_riding](screens/home_riding.png) [logs](screens/logs.png) [mirror](screens/mirror.png) [navigate](screens/navigate.png) [onboarding](screens/onboarding.png) [pocket_offer](screens/pocket_offer.png) [refuel](screens/refuel.png) [ride](screens/ride.png) [route_verdict](screens/route_verdict.png) [scan](screens/scan.png) [settings](screens/settings.png) [settings_music](screens/settings_music.png) [trips](screens/trips.png)

## E2E `cfdl16` (fake dash `cfdl16`, 45 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.27 s, canvas 800x384 |
| frames | 385 total, 44 keyframes (11% of session 1), avg 22517 B, first frame 0.265 s after 113 |
| pulls | stream 8.54 fps; 114→frame p50 2.09 ms, p95 604.1 ms, max 686.62 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.03 s, max 1.214 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x384, 385 decoded / 385 received, 0 error line(s)  |
| phone identity | phoneUUID=33de37d1-e273-4b2e-b4b1-7c8b736aa662, pubkey=sha256:f0560ba788406c24, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 22 beats, max gap 2.061 s; ctrl2: 22 beats, max gap 2.069 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 2), link reconnecting (2), ever streaming: True, frames sent 385 (max 385), keyframes 44, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 386, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 386}; engine {"avg_encode_ms": 6.8, "avg_render_ms": 14, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 386, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 386, "output_keyframes": 44, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 385, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 386, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 158 lines (`e2e-cfdl16/app-log.txt`)

Screenshots: [app_after.png](e2e-cfdl16/app_after.png), [app_streaming_1.png](e2e-cfdl16/app_streaming_1.png), [app_streaming_2.png](e2e-cfdl16/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-cfdl16/frames/dash_01.jpg), [dash_02.jpg](e2e-cfdl16/frames/dash_02.jpg), [dash_03.jpg](e2e-cfdl16/frames/dash_03.jpg), [dash_04.jpg](e2e-cfdl16/frames/dash_04.jpg), [dash_05.jpg](e2e-cfdl16/frames/dash_05.jpg), [dash_06.jpg](e2e-cfdl16/frames/dash_06.jpg), [dash_07.jpg](e2e-cfdl16/frames/dash_07.jpg), [dash_08.jpg](e2e-cfdl16/frames/dash_08.jpg), [dash_09.jpg](e2e-cfdl16/frames/dash_09.jpg), [dash_10.jpg](e2e-cfdl16/frames/dash_10.jpg), [dash_11.jpg](e2e-cfdl16/frames/dash_11.jpg), [dash_first.png](e2e-cfdl16/frames/dash_first.png), [dash_last.png](e2e-cfdl16/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
03:33:51.923 I/LINK: hb#9 probed=true video=true framesSent=376 openServers=3 state=streaming pulls/s=9.2
03:33:53.326 I/LINK: [:10922] bike closed
03:33:53.326 I/LINK: [:10922] bike closed
03:33:53.326 I/LINK: [:10921] media closed
03:33:53.328 I/LINK: [:10920] media closed
03:33:53.328 I/VIDEO: media sockets closed → queue flushed
03:33:53.328 I/LINK: [state] reconnecting (1)
03:33:53.328 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
03:33:53.328 I/STATE: [state] Link dropped — reconnecting… — attempt 1
03:33:54.339 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:33:54.341 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:33:54.345 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:33:55.115 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:33:55.117 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 1 ms
03:33:55.117 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:33:56.950 I/LINK: hb#10 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=1.6
03:33:59.125 I/LINK: [state] reconnecting (2)
03:33:59.125 I/STATE: [state] Link dropped — reconnecting… — attempt 2
03:33:59.125 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
03:34:00.630 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:34:00.631 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:34:00.631 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:34:01.423 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:34:01.424 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:34:01.424 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
```
</details>

## E2E `cfdl26` (fake dash `cfdl26`, 30 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.312 s, canvas 800x944 |
| frames | 216 total, 29 keyframes (13% of session 1), avg 55739 B, first frame 0.232 s after 113 |
| pulls | stream 7.11 fps; 114→frame p50 28.61 ms, p95 651.32 ms, max 1053.43 ms |
| SPS | profile_idc 66, level_idc 31, 800x944, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.079 s, max 1.672 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x944, 216 decoded / 216 received, 0 error line(s)  |
| phone identity | phoneUUID=91ae92b0-f7d9-4e83-8367-01d9e5af34d5, pubkey=sha256:1cb59732c727ffea, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=128, supportScreenTouch=False |
| heartbeats | ctrl1: 15 beats, max gap 2.186 s; ctrl2: 15 beats, max gap 2.461 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 3), link reconnecting (3), ever streaming: True, frames sent 216 (max 216), keyframes 29, missed pulls 0, profile CFDL26 / MotoPlay Portrait (1000 MT-X), canvas 800x944, dash CFMOTO-805120 sdk=1.1.4; projection {"bitrate": 3375000, "encoded_frames": 218, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 218}; engine {"avg_encode_ms": 16.5, "avg_render_ms": 21.6, "background_s": 0, "budget_fps": null, "canvas": "800x944", "demotions": 0, "encode_submissions": 218, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 218, "output_keyframes": 29, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 216, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 218, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 178 lines (`e2e-cfdl26/app-log.txt`)

Screenshots: [app_after.png](e2e-cfdl26/app_after.png), [app_streaming_1.png](e2e-cfdl26/app_streaming_1.png), [app_streaming_2.png](e2e-cfdl26/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-cfdl26/frames/dash_01.jpg), [dash_02.jpg](e2e-cfdl26/frames/dash_02.jpg), [dash_03.jpg](e2e-cfdl26/frames/dash_03.jpg), [dash_04.jpg](e2e-cfdl26/frames/dash_04.jpg), [dash_05.jpg](e2e-cfdl26/frames/dash_05.jpg), [dash_06.jpg](e2e-cfdl26/frames/dash_06.jpg), [dash_07.jpg](e2e-cfdl26/frames/dash_07.jpg), [dash_08.jpg](e2e-cfdl26/frames/dash_08.jpg), [dash_09.jpg](e2e-cfdl26/frames/dash_09.jpg), [dash_10.jpg](e2e-cfdl26/frames/dash_10.jpg), [dash_11.jpg](e2e-cfdl26/frames/dash_11.jpg), [dash_first.png](e2e-cfdl26/frames/dash_first.png), [dash_last.png](e2e-cfdl26/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
03:34:54.502 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:34:54.503 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:34:54.503 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:34:56.656 I/LINK: hb#7 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=1.2
03:34:57.823 D/NAV: [speed] maxspeed lookup failed: no internet connection
03:34:58.551 I/LINK: [state] reconnecting (2)
03:34:58.551 I/STATE: [state] Link dropped — reconnecting… — attempt 2
03:34:58.551 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
03:35:00.076 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:35:00.077 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:35:00.078 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:35:00.830 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:35:00.831 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:35:00.831 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:35:01.659 I/LINK: hb#8 probed=false video=false framesSent=0 openServers=3 state=reconnecting (2) pulls/s=0.0
03:35:04.836 I/LINK: [state] reconnecting (3)
03:35:04.836 I/STATE: [state] Link dropped — reconnecting… — attempt 3
03:35:04.836 I/LINK: [reconnect] link lost — re-probing (attempt 3/20) in 2000ms
03:35:06.674 I/LINK: hb#9 probed=false video=false framesSent=0 openServers=3 state=reconnecting (3) pulls/s=0.0
03:35:06.842 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:35:06.843 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:35:06.843 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:35:07.595 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:35:07.595 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:35:07.595 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
```
</details>

## E2E `music` (fake dash `cfdl16`, 36 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.349 s, canvas 800x384 |
| frames | 200 total, 33 keyframes (16% of session 1), avg 19913 B, first frame 0.223 s after 113 |
| pulls | stream 5.5 fps; 114→frame p50 1.97 ms, p95 706.97 ms, max 1254.76 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.131 s, max 1.914 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x384, 200 decoded / 200 received, 0 error line(s)  |
| phone identity | phoneUUID=6cdea0b5-7779-4c21-a8eb-f955fa8687ab, pubkey=sha256:089885b92add9095, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 18 beats, max gap 2.173 s; ctrl2: 18 beats, max gap 2.618 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 1), link reconnecting (1), ever streaming: True, frames sent 200 (max 200), keyframes 33, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 202, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 198}; engine {"avg_encode_ms": 4.9, "avg_render_ms": 5.1, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 202, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 202, "output_keyframes": 33, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 200, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 198, "repeated_frames": 4, "using_hardware_encoder": null}

App alive after the run: yes; app log: 176 lines (`e2e-music/app-log.txt`)

Screenshots: [app_after.png](e2e-music/app_after.png), [app_streaming_1.png](e2e-music/app_streaming_1.png), [app_streaming_2.png](e2e-music/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-music/frames/dash_01.jpg), [dash_02.jpg](e2e-music/frames/dash_02.jpg), [dash_03.jpg](e2e-music/frames/dash_03.jpg), [dash_04.jpg](e2e-music/frames/dash_04.jpg), [dash_05.jpg](e2e-music/frames/dash_05.jpg), [dash_06.jpg](e2e-music/frames/dash_06.jpg), [dash_07.jpg](e2e-music/frames/dash_07.jpg), [dash_08.jpg](e2e-music/frames/dash_08.jpg), [dash_09.jpg](e2e-music/frames/dash_09.jpg), [dash_10.jpg](e2e-music/frames/dash_10.jpg), [dash_first.png](e2e-music/frames/dash_first.png), [dash_last.png](e2e-music/frames/dash_last.png), [music_1_map_playing.png](e2e-music/frames/music_1_map_playing.png), [music_2_sheet.png](e2e-music/frames/music_2_sheet.png), [music_3_sheet_next.png](e2e-music/frames/music_3_sheet_next.png), [music_4_sheet_paused.png](e2e-music/frames/music_4_sheet_paused.png), [music_5_map_paused.png](e2e-music/frames/music_5_map_paused.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
03:38:21.615 D/RIDE: [dash] closeSheets
03:38:23.409 I/LINK: hb#6 probed=true video=true framesSent=131 openServers=3 state=streaming pulls/s=3.4
03:38:23.627 I/E2E: frame mark music_5_map_paused = 134
03:38:23.909 I/LINK: [hb] → PXC CAR_CTRL heartbeat #15
03:38:24.228 I/LINK: [hb] → PXC CAR_DATA heartbeat #15
03:38:28.420 I/LINK: hb#7 probed=true video=true framesSent=179 openServers=3 state=streaming pulls/s=9.6
03:38:28.541 I/LINK: [:10920] sent frame #180 (72537b, key)
03:38:28.823 I/LINK: [CLOCK-LAB] HU_TIME_SYNC → echo
03:38:28.823 I/LINK: [:10922] HU_TIME_SYNC #18 len=45 → ack 0x10601 mode=echo time=2026-12-26 03:38:28.821000000
03:38:29.758 D/NAV: [speed] maxspeed lookup failed: no internet connection
03:38:30.592 I/LINK: [:10922] bike closed
03:38:30.626 I/LINK: [:10922] bike closed
03:38:30.628 I/LINK: [:10921] media closed
03:38:30.628 I/LINK: [:10920] media closed
03:38:30.629 I/VIDEO: media sockets closed → queue flushed
03:38:30.629 I/LINK: [state] reconnecting (1)
03:38:30.629 I/STATE: [state] Link dropped — reconnecting… — attempt 1
03:38:30.629 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
03:38:31.631 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:38:31.632 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:38:31.637 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:38:32.409 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:38:32.410 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:38:32.410 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:38:33.450 I/LINK: hb#8 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=4.0
```
</details>

## E2E `locked` (fake dash `cfdl16`, 60 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.257 s, canvas 800x384 |
| frames | 404 total, 57 keyframes (14% of session 1), avg 24392 B, first frame 0.171 s after 113 |
| pulls | stream 6.73 fps; 114→frame p50 9.0 ms, p95 622.81 ms, max 752.96 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.068 s, max 1.752 s |
| decode (ffprobe/ffmpeg, strict: `-xerror -err_detect +crccheck+bitstream+buffer+explode`) | decodable: **True**, h264 Constrained Baseline 800x384, 404 decoded / 404 received, 0 error line(s) ; lenient decode clean: True |
| phone identity | phoneUUID=3ba834b1-f05d-4fa2-a217-1f5cc85780e8, pubkey=sha256:e2d4821ba46e1e70, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 29 beats, max gap 2.1 s; ctrl2: 29 beats, max gap 2.099 s |

Findings:

| severity | rule | count | message |
|---|---|---|---|
| info | LOCKED_ONE_VARIANT | 1 | one SPS/PPS variant over the run: both encoders wrote the same SPS/PPS, or no switch happened (the app's `[switch] first … IDR on the wire … (dump frame #k)` lines tell) |

SPS/PPS variants on the wire (one per encoder that fed the dash):

| # | first frame | frames | profile | constraints | level | size | poc | refs | frame_num bits | vui | reorder | picture |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1 | 404 | 66 | 0xE0 | 31 | 800x384 | 0 | 2 | 5 | True | - | [dash_variant_1.png](e2e-locked/frames/dash_variant_1.png) |

SPS #1 `2742e01fa91819063602d4080808c2b5ef7c04` PPS `28de09c8`

Encoder switches checked on the wire (L8 frame = SPS+PPS+IDR of the logged size): vt-hw at #1, vt-sw at #157, vt-hw at #272

One SPS/PPS variant: both encoders wrote the same SPS/PPS (switches verified at #157 and #272).

<details><summary>Lock lines of the app log (25)</summary>

```
03:38:51.605 I/VIDEO: [hold] first IDR 4279b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:38:52.493 I/VIDEO: [vt-list] avc1 encoders: anon-1 name=Dynamically Registered avc1 Video Encoder hw=false
03:38:52.663 I/VIDEO: [own] first IDR 29593b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:38:52.664 I/VIDEO: [switch] first vt-hw IDR on the wire: 29593b (dump frame #1)
03:39:07.779 I/E2E: simulated lock at +15.0s
03:39:07.779 I/APP: scene active → inactive (own UI session, streaming)
03:39:07.799 I/VIDEO: [hold] first IDR 4279b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:39:07.831 I/VIDEO: [own-sw-pre] first IDR 27469b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:39:07.832 I/VIDEO: [bg] pre-warm vt-sw at inactive: create=noErr hw=? probe=IDR 27469b in 23ms
03:39:08.249 I/APP: scene inactive → background (own UI session, streaming)
03:39:08.254 I/VIDEO: [bg] enter: canvas 800x384 policy=vtsw rungs=vt-sw,hold last-live-idr=69889b hold-idrs=2
03:39:08.264 I/VIDEO: [bg] try vt-sw (pre-warmed): create=noErr hw=? probe=IDR 30317b in 7ms sps=ok → accepted
03:39:08.264 I/VIDEO: [switch] vt-hw → vt-sw: gate closed; next frame on the wire is an IDR (dump frame #157)
03:39:08.264 I/VIDEO: background → backgroundSoftware @8fps (encoder vt-sw, 3375kbps)
03:39:08.265 I/VIDEO: [switch] first vt-sw IDR on the wire: 30317b, 0.00s after the switch (dump frame #157)
03:39:18.279 I/VIDEO: [bg] +10s mode=backgroundSoftware enc=vt-sw cap=8fps out=4.0fps pulls=4.0/s served=40 (hold 0, fallback 0, none 0) errs=0 render=6.0ms enc=6.1ms cpu=18% thermal=none lowPower=false q=0
03:39:20.356 I/APP: [lock] 12s locked link=streaming wifi=up pulls=4.0/s dash=backgroundSoftware vt-sw 4.0fps gps=1s heading=1s batt=?% unknown thermal=none lowPower=false
03:39:28.270 I/VIDEO: [bg] +20s mode=backgroundSoftware enc=vt-sw cap=8fps out=4.0fps pulls=4.0/s served=78 (hold 0, fallback 0, none 0) errs=0 render=6.5ms enc=5.2ms cpu=16% thermal=none lowPower=false q=0
03:39:37.749 I/E2E: simulated unlock at +45.0s
03:39:37.749 I/APP: scene background → inactive after 29s (own UI session, streaming)
03:39:37.750 I/APP: scene inactive → active (own UI session, streaming)
03:39:37.755 I/VIDEO: [switch] vt-sw → vt-hw: gate closed; next frame on the wire is an IDR (dump frame #272)
03:39:37.760 I/VIDEO: foreground → hardware encoder, IDR forced (background 30s: vt-sw 115 frames 26 IDR 0 errors enc 5.2ms; hold served 0)
03:39:37.774 I/VIDEO: [own] first IDR 28615b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:39:37.775 I/VIDEO: [switch] first vt-hw IDR on the wire: 28615b, 0.02s after the switch (dump frame #272)
```
</details>

App status (`app-status.json`, last write): phase **reconnecting** (attempt 2), link reconnecting (2), ever streaming: True, frames sent 404 (max 404), keyframes 57, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 406, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 405}; engine {"avg_encode_ms": 5.2, "avg_render_ms": 6.5, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 405, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 406, "output_keyframes": 57, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 404, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 405, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 195 lines (`e2e-locked/app-log.txt`)

Screenshots: [app_after.png](e2e-locked/app_after.png), [app_streaming_1.png](e2e-locked/app_streaming_1.png), [app_streaming_2.png](e2e-locked/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-locked/frames/dash_01.jpg), [dash_02.jpg](e2e-locked/frames/dash_02.jpg), [dash_03.jpg](e2e-locked/frames/dash_03.jpg), [dash_04.jpg](e2e-locked/frames/dash_04.jpg), [dash_05.jpg](e2e-locked/frames/dash_05.jpg), [dash_06.jpg](e2e-locked/frames/dash_06.jpg), [dash_07.jpg](e2e-locked/frames/dash_07.jpg), [dash_08.jpg](e2e-locked/frames/dash_08.jpg), [dash_09.jpg](e2e-locked/frames/dash_09.jpg), [dash_10.jpg](e2e-locked/frames/dash_10.jpg), [dash_11.jpg](e2e-locked/frames/dash_11.jpg), [dash_first.png](e2e-locked/frames/dash_first.png), [dash_last.png](e2e-locked/frames/dash_last.png), [dash_variant_1.png](e2e-locked/frames/dash_variant_1.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
03:39:52.577 I/LINK: [:10922] bike closed
03:39:52.577 I/LINK: [:10921] media closed
03:39:52.577 I/LINK: [:10922] bike closed
03:39:52.578 I/LINK: [:10920] media closed
03:39:52.578 I/VIDEO: media sockets closed → queue flushed
03:39:52.579 I/LINK: [state] reconnecting (1)
03:39:52.579 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
03:39:52.579 I/STATE: [state] Link dropped — reconnecting… — attempt 1
03:39:52.690 D/NAV: [speed] maxspeed lookup failed: no internet connection
03:39:53.590 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:39:53.592 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:39:53.611 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:39:54.376 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:39:54.377 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:39:54.378 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:39:56.936 I/LINK: hb#13 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=0.4
03:39:58.384 I/LINK: [state] reconnecting (2)
03:39:58.384 I/STATE: [state] Link dropped — reconnecting… — attempt 2
03:39:58.385 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
03:39:59.923 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:39:59.924 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:39:59.924 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:40:00.685 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:40:00.685 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:40:00.686 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
```
</details>

## E2E `locked-cpu` (fake dash `cfdl16`, 60 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 1 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.274 s, canvas 800x384 |
| frames | 295 total, 49 keyframes (16% of session 1), avg 22771 B, first frame 0.173 s after 113 |
| pulls | stream 4.89 fps; 114→frame p50 0.87 ms, p95 1472.61 ms, max 1805.02 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.239 s, max 1.806 s |
| decode (ffprobe/ffmpeg, strict: `-xerror -err_detect +crccheck+bitstream+buffer+explode`) | decodable: **True**, h264 Constrained Baseline 800x384, 295 decoded / 295 received, 0 error line(s) ; lenient decode clean: True |
| phone identity | phoneUUID=34b4396b-4b35-4a37-ad8f-cc5ca26267c3, pubkey=sha256:91123a73f2954283, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 29 beats, max gap 2.187 s; ctrl2: 29 beats, max gap 2.187 s |

Findings:

| severity | rule | count | message |
|---|---|---|---|
| warning | PULL_SLOW | 12 | 114 answered after 1.71 s (Android gives up at 1.5 s; dash drops at ~9 s) |

SPS/PPS variants on the wire (one per encoder that fed the dash):

| # | first frame | frames | profile | constraints | level | size | poc | refs | frame_num bits | vui | reorder | picture |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1 | 275 | 66 | 0xE0 | 31 | 800x384 | 0 | 2 | 5 | True | - | [dash_variant_1.png](e2e-locked-cpu/frames/dash_variant_1.png) |
| 2 | 148 | 20 | 66 | 0xC0 | 31 | 800x384 | 2 | 1 | 8 | True | 0 | - |

SPS #1 `2742e01fa91819063602d4080808c2b5ef7c04` PPS `28de09c8`

SPS #2 `6742c01f95a0320c69a830303036850aa8` PPS `68ce3c80`

Encoder switches checked on the wire (L8 frame = SPS+PPS+IDR of the logged size): vt-hw at #1, cpu-swift at #148, vt-hw at #168

<details><summary>Lock lines of the app log (23)</summary>

```
03:40:13.262 I/VIDEO: [hold] first IDR 4279b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:40:14.169 I/VIDEO: [vt-list] avc1 encoders: anon-1 name=Dynamically Registered avc1 Video Encoder hw=false
03:40:14.341 I/VIDEO: [own] first IDR 29675b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:40:14.341 I/VIDEO: [switch] first vt-hw IDR on the wire: 29675b (dump frame #1)
03:40:29.455 I/E2E: simulated lock at +15.0s
03:40:29.455 I/APP: scene active → inactive (own UI session, streaming)
03:40:29.476 I/VIDEO: [hold] first IDR 4279b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:40:29.928 I/APP: scene inactive → background (own UI session, streaming)
03:40:29.932 I/VIDEO: [bg] enter: canvas 800x384 policy=cpu rungs=cpu-swift,hold last-live-idr=69820b hold-idrs=2
03:40:31.415 I/VIDEO: [bg] try cpu-swift: configure=ok probe=IDR 24058b in 1478ms sps=ok → accepted
03:40:31.416 I/VIDEO: [switch] vt-hw → cpu-swift: gate closed; next frame on the wire is an IDR (dump frame #148)
03:40:31.416 I/VIDEO: background → backgroundSoftware @8fps (encoder cpu-swift, 3375kbps)
03:40:31.417 I/VIDEO: [switch] first cpu-swift IDR on the wire: 24058b, 0.00s after the switch (dump frame #148)
03:40:41.663 I/VIDEO: [bg] +12s mode=backgroundSoftware enc=cpu-swift cap=8fps out=1.0fps pulls=0.5/s served=8 (hold 0, fallback 0, none 0) errs=0 render=6.2ms enc=1468.1ms cpu=109% thermal=none lowPower=false q=0
03:40:42.031 I/APP: [lock] 12s locked link=streaming wifi=up pulls=1.0/s dash=backgroundSoftware cpu-swift 1.0fps gps=0s heading=0s batt=?% unknown thermal=none lowPower=false
03:40:52.514 I/VIDEO: [bg] +23s mode=backgroundSoftware enc=cpu-swift cap=8fps out=1.0fps pulls=0.5/s served=15 (hold 0, fallback 0, none 0) errs=0 render=6.2ms enc=1506.0ms cpu=110% thermal=none lowPower=false q=0
03:40:59.448 I/E2E: simulated unlock at +45.0s
03:40:59.449 I/APP: scene background → inactive after 30s (own UI session, streaming)
03:40:59.449 I/APP: scene inactive → active (own UI session, streaming)
03:41:00.867 I/VIDEO: [switch] cpu-swift → vt-hw: gate closed; next frame on the wire is an IDR (dump frame #168)
03:41:00.875 I/VIDEO: foreground → hardware encoder, IDR forced (background 31s: cpu-swift 20 frames 20 IDR 0 errors enc 1568.4ms; hold served 0)
03:41:00.902 I/VIDEO: [own] first IDR 28644b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
03:41:00.915 I/VIDEO: [switch] first vt-hw IDR on the wire: 28644b, 0.05s after the switch (dump frame #168)
```
</details>

App status (`app-status.json`, last write): phase **reconnecting** (attempt 2), link reconnecting (2), ever streaming: True, frames sent 295 (max 295), keyframes 49, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 296, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 295}; engine {"avg_encode_ms": 4.4, "avg_render_ms": 5.6, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 295, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 296, "output_keyframes": 49, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 295, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 295, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 189 lines (`e2e-locked-cpu/app-log.txt`)

Screenshots: [app_after.png](e2e-locked-cpu/app_after.png), [app_streaming_1.png](e2e-locked-cpu/app_streaming_1.png), [app_streaming_2.png](e2e-locked-cpu/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-locked-cpu/frames/dash_01.jpg), [dash_02.jpg](e2e-locked-cpu/frames/dash_02.jpg), [dash_03.jpg](e2e-locked-cpu/frames/dash_03.jpg), [dash_04.jpg](e2e-locked-cpu/frames/dash_04.jpg), [dash_05.jpg](e2e-locked-cpu/frames/dash_05.jpg), [dash_06.jpg](e2e-locked-cpu/frames/dash_06.jpg), [dash_07.jpg](e2e-locked-cpu/frames/dash_07.jpg), [dash_08.jpg](e2e-locked-cpu/frames/dash_08.jpg), [dash_09.jpg](e2e-locked-cpu/frames/dash_09.jpg), [dash_10.jpg](e2e-locked-cpu/frames/dash_10.jpg), [dash_11.jpg](e2e-locked-cpu/frames/dash_11.jpg), [dash_12.jpg](e2e-locked-cpu/frames/dash_12.jpg), [dash_first.png](e2e-locked-cpu/frames/dash_first.png), [dash_variant_1.png](e2e-locked-cpu/frames/dash_variant_1.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
03:41:14.591 I/LINK: [:10922] bike closed
03:41:14.591 I/LINK: [:10921] media closed
03:41:14.591 I/LINK: [:10922] bike closed
03:41:14.592 I/LINK: [:10920] media closed
03:41:14.592 I/VIDEO: media sockets closed → queue flushed
03:41:14.592 I/LINK: [state] reconnecting (1)
03:41:14.592 I/STATE: [state] Link dropped — reconnecting… — attempt 1
03:41:14.592 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
03:41:14.766 D/NAV: [speed] maxspeed lookup failed: no internet connection
03:41:15.617 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:41:15.618 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:41:15.621 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:41:16.380 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:41:16.380 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:41:16.380 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:41:18.540 I/LINK: hb#13 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=2.0
03:41:20.410 I/LINK: [state] reconnecting (2)
03:41:20.411 I/STATE: [state] Link dropped — reconnecting… — attempt 2
03:41:20.411 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
03:41:21.927 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:41:21.929 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:41:21.929 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:41:22.700 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:41:22.701 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:41:22.701 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
```
</details>

## E2E `reconnect` (fake dash `cfdl16`, 10 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 2 / 2 |
| session 1 | end: completed, handshake 0.304 s, canvas 800x384 |
| frames | 154 total, 10 keyframes (10% of session 1), avg 23087 B, first frame 0.173 s after 113 |
| session 2 | end: completed, handshake 0.253 s, canvas 800x384, 59 frames (10 keyframes), probe at 20.926 s |
| re-probe | 1.003 s after the previous session ended (accepted) |
| pulls | stream 9.5 fps; 114→frame p50 0.83 ms, p95 588.55 ms, max 621.56 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.07 s, max 1.655 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x384, 154 decoded / 154 received, 0 error line(s)  |
| phone identity | phoneUUID=3022a598-7662-4d23-861e-e476f8a9d89c, pubkey=sha256:266e82d2ded9e805, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 5 beats, max gap 2.065 s; ctrl2: 5 beats, max gap 2.034 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 3), link reconnecting (3), ever streaming: True, frames sent 154 (max 154), keyframes 20, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 158, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 158}; engine {"avg_encode_ms": 5.2, "avg_render_ms": 6.7, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 158, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 158, "output_keyframes": 20, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 154, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 158, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 228 lines (`e2e-reconnect/app-log.txt`)

Screenshots: [app_after.png](e2e-reconnect/app_after.png), [app_streaming_1.png](e2e-reconnect/app_streaming_1.png), [app_streaming_2.png](e2e-reconnect/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-reconnect/frames/dash_01.jpg), [dash_02.jpg](e2e-reconnect/frames/dash_02.jpg), [dash_03.jpg](e2e-reconnect/frames/dash_03.jpg), [dash_04.jpg](e2e-reconnect/frames/dash_04.jpg), [dash_05.jpg](e2e-reconnect/frames/dash_05.jpg), [dash_06.jpg](e2e-reconnect/frames/dash_06.jpg), [dash_07.jpg](e2e-reconnect/frames/dash_07.jpg), [dash_08.jpg](e2e-reconnect/frames/dash_08.jpg), [dash_09.jpg](e2e-reconnect/frames/dash_09.jpg), [dash_10.jpg](e2e-reconnect/frames/dash_10.jpg), [dash_11.jpg](e2e-reconnect/frames/dash_11.jpg), [dash_first.png](e2e-reconnect/frames/dash_first.png), [dash_last.png](e2e-reconnect/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
03:35:59.449 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:35:59.451 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:35:59.451 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:35:59.754 I/LINK: hb#5 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=3.0
03:36:03.484 I/LINK: [state] reconnecting (2)
03:36:03.485 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
03:36:03.485 I/STATE: [state] Link dropped — reconnecting… — attempt 2
03:36:04.770 I/LINK: hb#6 probed=false video=false framesSent=0 openServers=3 state=reconnecting (2) pulls/s=0.0
03:36:05.017 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:36:05.018 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:36:05.018 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:36:05.776 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:36:05.777 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:36:05.777 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:36:09.776 I/LINK: hb#7 probed=false video=false framesSent=0 openServers=3 state=reconnecting (2) pulls/s=0.0
03:36:09.817 I/LINK: [state] reconnecting (3)
03:36:09.818 I/STATE: [state] Link dropped — reconnecting… — attempt 3
03:36:09.818 I/LINK: [reconnect] link lost — re-probing (attempt 3/20) in 2000ms
03:36:11.050 D/NAV: [speed] maxspeed lookup failed: no internet connection
03:36:11.851 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:36:11.851 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:36:11.851 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:36:12.609 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:36:12.609 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:36:12.609 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
```
</details>

## E2E `stall` (fake dash `cfdl16`, 6 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.334 s, canvas 800x384 |
| frames | 114 total, 13 keyframes (11% of session 1), avg 23348 B, first frame 0.189 s after 113 |
| pulls | stream 9.48 fps, resume 9.48 fps; 114→frame p50 0.94 ms, p95 587.79 ms, max 665.49 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 0.984 s, max 1.558 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x384, 114 decoded / 114 received, 0 error line(s)  |
| phone identity | phoneUUID=ab47fe9a-9e87-4c2c-84fe-bea1e8635e7c, pubkey=sha256:90f4c4920eb5cbf4, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 12 beats, max gap 2.043 s; ctrl2: 12 beats, max gap 2.087 s |

Findings:

| severity | rule | count | message |
|---|---|---|---|
| info | WATCHDOG | 1 | the phone kept the link through a 12.0 s stall (Android's 5 s-tick watchdog fires between 8 and 13 s; --stall-seconds 14 makes a drop mandatory) |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 2), link reconnecting (2), ever streaming: True, frames sent 114 (max 114), keyframes 13, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 116, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 116}; engine {"avg_encode_ms": 4.5, "avg_render_ms": 5.1, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 116, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 116, "output_keyframes": 13, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 114, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 116, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 145 lines (`e2e-stall/app-log.txt`)

Screenshots: [app_after.png](e2e-stall/app_after.png), [app_streaming_1.png](e2e-stall/app_streaming_1.png), [app_streaming_2.png](e2e-stall/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-stall/frames/dash_01.jpg), [dash_02.jpg](e2e-stall/frames/dash_02.jpg), [dash_03.jpg](e2e-stall/frames/dash_03.jpg), [dash_04.jpg](e2e-stall/frames/dash_04.jpg), [dash_05.jpg](e2e-stall/frames/dash_05.jpg), [dash_06.jpg](e2e-stall/frames/dash_06.jpg), [dash_07.jpg](e2e-stall/frames/dash_07.jpg), [dash_08.jpg](e2e-stall/frames/dash_08.jpg), [dash_09.jpg](e2e-stall/frames/dash_09.jpg), [dash_10.jpg](e2e-stall/frames/dash_10.jpg), [dash_11.jpg](e2e-stall/frames/dash_11.jpg), [dash_first.png](e2e-stall/frames/dash_first.png), [dash_last.png](e2e-stall/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
03:36:51.118 I/LINK: [:10920] sent frame #60 (69903b, key)
03:36:51.831 I/LINK: hb#4 probed=true video=true framesSent=62 openServers=3 state=streaming pulls/s=1.2
03:36:56.152 D/NAV: [speed] maxspeed lookup failed: no internet connection
03:36:56.834 I/LINK: hb#5 probed=true video=true framesSent=111 openServers=3 state=streaming pulls/s=9.8
03:36:57.029 I/LINK: [:10922] bike closed
03:36:57.029 I/LINK: [:10922] bike closed
03:36:57.029 I/LINK: [:10921] media closed
03:36:57.029 I/LINK: [:10920] media closed
03:36:57.029 I/VIDEO: media sockets closed → queue flushed
03:36:57.029 I/LINK: [state] reconnecting (1)
03:36:57.029 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
03:36:57.029 I/STATE: [state] Link dropped — reconnecting… — attempt 1
03:36:58.034 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:36:58.034 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:36:58.040 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:36:58.830 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:36:58.830 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:36:58.831 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:37:01.871 I/LINK: hb#6 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=0.4
03:37:02.877 I/LINK: [state] reconnecting (2)
03:37:02.878 I/STATE: [state] Link dropped — reconnecting… — attempt 2
03:37:02.878 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
03:37:04.414 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:37:04.415 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:37:04.415 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
```
</details>

## E2E `touch` (fake dash `mt800`, 15 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.311 s, canvas 1280x576 |
| frames | 146 total, 15 keyframes (10% of session 1), avg 18875 B, first frame 0.17 s after 113 |
| pulls | stream 9.62 fps; 114→frame p50 1.17 ms, p95 583.26 ms, max 640.14 ms |
| SPS | profile_idc 66, level_idc 31, 1280x576, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.023 s, max 1.048 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 1280x576, 146 decoded / 146 received, 0 error line(s)  |
| phone identity | phoneUUID=0c048ce4-fc80-46eb-866a-197987ec870a, pubkey=sha256:602f5cf1f8689743, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=128, supportScreenTouch=True |
| heartbeats | ctrl1: 7 beats, max gap 2.035 s; ctrl2: 7 beats, max gap 2.029 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 2), link reconnecting (2), ever streaming: True, frames sent 146 (max 146), keyframes 15, missed pulls 0, profile CFDL26 / MotoPlay Landscape (800MT), canvas 1280x576, dash CFMOTO1565 sdk=1.1.2; projection {"bitrate": 3375000, "encoded_frames": 147, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 147}; engine {"avg_encode_ms": 6.2, "avg_render_ms": 9, "background_s": 0, "budget_fps": null, "canvas": "1280x576", "demotions": 0, "encode_submissions": 147, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 147, "output_keyframes": 15, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 146, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 147, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 169 lines (`e2e-touch/app-log.txt`)

Screenshots: [app_after.png](e2e-touch/app_after.png), [app_streaming_1.png](e2e-touch/app_streaming_1.png), [app_streaming_2.png](e2e-touch/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-touch/frames/dash_01.jpg), [dash_02.jpg](e2e-touch/frames/dash_02.jpg), [dash_03.jpg](e2e-touch/frames/dash_03.jpg), [dash_04.jpg](e2e-touch/frames/dash_04.jpg), [dash_05.jpg](e2e-touch/frames/dash_05.jpg), [dash_06.jpg](e2e-touch/frames/dash_06.jpg), [dash_07.jpg](e2e-touch/frames/dash_07.jpg), [dash_08.jpg](e2e-touch/frames/dash_08.jpg), [dash_09.jpg](e2e-touch/frames/dash_09.jpg), [dash_10.jpg](e2e-touch/frames/dash_10.jpg), [dash_11.jpg](e2e-touch/frames/dash_11.jpg), [dash_first.png](e2e-touch/frames/dash_first.png), [dash_last.png](e2e-touch/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
03:37:23.185 I/LINK: [hb] → PXC CAR_DATA heartbeat #3
03:37:23.297 I/LINK: [:10922] CFDL26 ctrl 0x10750 (?) len=0 → ack 0x10751 (empty)
03:37:26.772 I/LINK: hb#2 probed=true video=true framesSent=93 openServers=3 state=streaming pulls/s=9.2
03:37:28.834 D/NAV: [speed] maxspeed lookup failed: no internet connection
03:37:29.299 I/LINK: [:10922] CFDL26 ctrl 0x10750 (?) len=0 → ack 0x10751 (empty)
03:37:29.764 I/LINK: [:10920] sent frame #120 (124307b, key)
03:37:31.810 I/LINK: hb#3 probed=true video=true framesSent=139 openServers=3 state=streaming pulls/s=9.2
03:37:32.702 I/LINK: [:10922] bike closed
03:37:32.702 I/LINK: [:10922] bike closed
03:37:32.702 I/LINK: [:10921] media closed
03:37:32.702 I/LINK: [:10920] media closed
03:37:32.702 I/VIDEO: media sockets closed → queue flushed
03:37:32.702 I/LINK: [state] reconnecting (1)
03:37:32.702 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
03:37:32.702 I/STATE: [state] Link dropped — reconnecting… — attempt 1
03:37:33.716 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
03:37:33.717 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:37:33.721 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:37:34.475 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
03:37:34.476 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
03:37:34.476 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
03:37:36.824 I/LINK: hb#4 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=1.4
03:37:38.491 I/LINK: [state] reconnecting (2)
03:37:38.491 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
03:37:38.491 I/STATE: [state] Link dropped — reconnecting… — attempt 2
```
</details>

PNGs quantized with pngquant: 53.7 MB → 15.3 MB.

(25 optional file(s) dropped to stay under 14 MB)

Total artifact size: 14.0 MB
