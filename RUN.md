# OpenCfMoto iOS — CI e2e run

- commit: `4839439bff12e7ff091041fa9abb11c0bf07d76d` (main)
- run: https://github.com/Kevinparra535/opencfmoto-ios/actions/runs/52585735308
- date: 2026-12-29T18:28:37Z
- Xcode: Xcode 16.4 Build version 16F6; macOS 15.8.3
- simulator: iPhone 16, iOS 26.2 (`06AAB959-2B6C-4DF0-98E2-359877513300`)
- app: `com.example.opencfmoto` built Debug for the simulator with `CODE_SIGNING_ALLOWED=NO`

| step | seconds | status |
|---|---|---|
| prepare | 71 | ok |
| build | 336 | ok |
| install | 25 | ok |
| screenshots | 2379 | ok |
| ffmpeg | 0 | 0 |
| e2e cfdl16 | 68 | done |
| e2e cfdl26 | 51 | done |
| e2e reconnect | 41 | done |
| e2e stall | 40 | done |
| e2e touch | 34 | done |
| e2e music | 55 | done |
| e2e locked | 78 | done |
| e2e locked-cpu | 78 | done |

E2E results: cfdl16 PASS (required), cfdl26 PASS (required), music PASS (required), locked PASS, locked-cpu PASS, reconnect PASS, stall PASS, touch PASS

## Build: ok

## Screenshots (179)

[about](screens/about.png) [bike_dash_route](screens/bike_dash_route.png) [bike_dash_route_music](screens/bike_dash_route_music.png) [cloud_found](screens/cloud_found.png) [controls](screens/controls.png) [controls_star](screens/controls_star.png) [controls_starhint](screens/controls_starhint.png) [dash](screens/dash.png) [dash_landscape](screens/dash_landscape.png) [dash_music](screens/dash_music.png) [dash_route](screens/dash_route.png) [deck](screens/deck.png) [deck_ahead](screens/deck_ahead.png) [deck_stay](screens/deck_stay.png) [es_bike_dash_route](screens/es_bike_dash_route.png) [es_bike_dash_route_music](screens/es_bike_dash_route_music.png) [es_cloud_found](screens/es_cloud_found.png) [es_cloud_found_ax](screens/es_cloud_found_ax.png) [es_cloud_off](screens/es_cloud_off.png) [es_cloud_on](screens/es_cloud_on.png) [es_co_fuel_picker](screens/es_co_fuel_picker.png) [es_co_refuel](screens/es_co_refuel.png) [es_controls_star](screens/es_controls_star.png) [es_controls_starhint](screens/es_controls_starhint.png) [es_dash](screens/es_dash.png) [es_dash_music](screens/es_dash_music.png) [es_dash_route](screens/es_dash_route.png) [es_deck](screens/es_deck.png) [es_deck_ahead](screens/es_deck_ahead.png) [es_deck_missed](screens/es_deck_missed.png) [es_deck_music](screens/es_deck_music.png) [es_deck_places](screens/es_deck_places.png) [es_deck_preview](screens/es_deck_preview.png) [es_deck_ride](screens/es_deck_ride.png) [es_deck_route](screens/es_deck_route.png) [es_deck_stay](screens/es_deck_stay.png) [es_deck_stop](screens/es_deck_stop.png) [es_deck_stops](screens/es_deck_stops.png) [es_fuel](screens/es_fuel.png) [es_fuel_edit](screens/es_fuel_edit.png) [es_fuel_level](screens/es_fuel_level.png) [es_fuel_picker](screens/es_fuel_picker.png) [es_fuel_picker_ax](screens/es_fuel_picker_ax.png) [es_fuel_reading](screens/es_fuel_reading.png) [es_fuel_setup](screens/es_fuel_setup.png) [es_garage](screens/es_garage.png) [es_garage_adapter](screens/es_garage_adapter.png) [es_garage_ax](screens/es_garage_ax.png) [es_garage_bikes](screens/es_garage_bikes.png) [es_garage_range](screens/es_garage_range.png) [es_garage_range_ax](screens/es_garage_range_ax.png) [es_gpx_preview](screens/es_gpx_preview.png) [es_home](screens/es_home.png) [es_home_arrived](screens/es_home_arrived.png) [es_home_destination](screens/es_home_destination.png) [es_home_destination_ax](screens/es_home_destination_ax.png) [es_home_failed](screens/es_home_failed.png) [es_home_firsttime](screens/es_home_firsttime.png) [es_home_fuel_aged](screens/es_home_fuel_aged.png) [es_home_fuel_check](screens/es_home_fuel_check.png) [es_home_fuel_gap](screens/es_home_fuel_gap.png) [es_home_fuel_low](screens/es_home_fuel_low.png) [es_home_fuel_low_ax](screens/es_home_fuel_low_ax.png) [es_home_fuel_moving](screens/es_home_fuel_moving.png) [es_home_fuel_nogps](screens/es_home_fuel_nogps.png) [es_home_fuel_norefuel](screens/es_home_fuel_norefuel.png) [es_home_fuel_partial](screens/es_home_fuel_partial.png) [es_home_fuel_reserve](screens/es_home_fuel_reserve.png) [es_home_guided](screens/es_home_guided.png) [es_home_help](screens/es_home_help.png) [es_home_joining](screens/es_home_joining.png) [es_home_landscape](screens/es_home_landscape.png) [es_home_linked](screens/es_home_linked.png) [es_home_linked_ax](screens/es_home_linked_ax.png) [es_home_low](screens/es_home_low.png) [es_home_mirroring](screens/es_home_mirroring.png) [es_home_mode](screens/es_home_mode.png) [es_home_paused](screens/es_home_paused.png) [es_home_ready_ax](screens/es_home_ready_ax.png) [es_home_riding](screens/es_home_riding.png) [es_home_riding_ax](screens/es_home_riding_ax.png) [es_home_search](screens/es_home_search.png) [es_home_today](screens/es_home_today.png) [es_home_waiting](screens/es_home_waiting.png) [es_place_card](screens/es_place_card.png) [es_place_landscape](screens/es_place_landscape.png) [es_place_photo](screens/es_place_photo.png) [es_place_photo_ax](screens/es_place_photo_ax.png) [es_place_plain](screens/es_place_plain.png) [es_plans](screens/es_plans.png) [es_plans_ax](screens/es_plans_ax.png) [es_plans_date](screens/es_plans_date.png) [es_plans_days](screens/es_plans_days.png) [es_plans_days_ax](screens/es_plans_days_ax.png) [es_plans_daysdetail](screens/es_plans_daysdetail.png) [es_plans_daysdetail_ax](screens/es_plans_daysdetail_ax.png) [es_plans_daysleep](screens/es_plans_daysleep.png) [es_plans_dayslist](screens/es_plans_dayslist.png) [es_plans_daysnight](screens/es_plans_daysnight.png) [es_plans_daysplan](screens/es_plans_daysplan.png) [es_plans_detail](screens/es_plans_detail.png) [es_plans_detail_ax](screens/es_plans_detail_ax.png) [es_plans_edit](screens/es_plans_edit.png) [es_plans_edit_ax](screens/es_plans_edit_ax.png) [es_plans_edit_landscape](screens/es_plans_edit_landscape.png) [es_plans_empty](screens/es_plans_empty.png) [es_plans_new](screens/es_plans_new.png) [es_plans_nothing](screens/es_plans_nothing.png) [es_plans_noway](screens/es_plans_noway.png) [es_plans_nowayedit](screens/es_plans_nowayedit.png) [es_plans_order](screens/es_plans_order.png) [es_plans_party](screens/es_plans_party.png) [es_plans_party_ax](screens/es_plans_party_ax.png) [es_plans_partyadd](screens/es_plans_partyadd.png) [es_plans_partyempty](screens/es_plans_partyempty.png) [es_plans_partygap](screens/es_plans_partygap.png) [es_plans_partyhand](screens/es_plans_partyhand.png) [es_plans_partyhand_ax](screens/es_plans_partyhand_ax.png) [es_plans_partymine](screens/es_plans_partymine.png) [es_plans_partymine_ax](screens/es_plans_partymine_ax.png) [es_plans_partyused](screens/es_plans_partyused.png) [es_plans_place](screens/es_plans_place.png) [es_plans_received](screens/es_plans_received.png) [es_plans_received_ax](screens/es_plans_received_ax.png) [es_plans_receivedbad](screens/es_plans_receivedbad.png) [es_plans_road](screens/es_plans_road.png) [es_plans_road_ax](screens/es_plans_road_ax.png) [es_plans_search](screens/es_plans_search.png) [es_plans_share](screens/es_plans_share.png) [es_plans_share_ax](screens/es_plans_share_ax.png) [es_plans_start](screens/es_plans_start.png) [es_plans_stop](screens/es_plans_stop.png) [es_plans_stop_ax](screens/es_plans_stop_ax.png) [es_plans_touch](screens/es_plans_touch.png) [es_plans_town](screens/es_plans_town.png) [es_pocket_offer](screens/es_pocket_offer.png) [es_refuel](screens/es_refuel.png) [es_route_verdict](screens/es_route_verdict.png) [es_route_verdict_reserve](screens/es_route_verdict_reserve.png) [es_settings](screens/es_settings.png) [es_settings_music](screens/es_settings_music.png) [fuel](screens/fuel.png) [fuel_edit](screens/fuel_edit.png) [fuel_picker](screens/fuel_picker.png) [garage](screens/garage.png) [garage_range](screens/garage_range.png) [gpx_preview](screens/gpx_preview.png) [home](screens/home.png) [home_destination](screens/home_destination.png) [home_fuel_moving](screens/home_fuel_moving.png) [home_fuel_reserve](screens/home_fuel_reserve.png) [home_fuel_setup](screens/home_fuel_setup.png) [home_linked](screens/home_linked.png) [home_riding](screens/home_riding.png) [home_today](screens/home_today.png) [logs](screens/logs.png) [mirror](screens/mirror.png) [navigate](screens/navigate.png) [onboarding](screens/onboarding.png) [place_photo](screens/place_photo.png) [plans](screens/plans.png) [plans_days](screens/plans_days.png) [plans_daysdetail](screens/plans_daysdetail.png) [plans_detail](screens/plans_detail.png) [plans_edit](screens/plans_edit.png) [plans_party](screens/plans_party.png) [plans_partyadd](screens/plans_partyadd.png) [plans_partymine](screens/plans_partymine.png) [plans_received](screens/plans_received.png) [plans_road](screens/plans_road.png) [plans_share](screens/plans_share.png) [pocket_offer](screens/pocket_offer.png) [refuel](screens/refuel.png) [ride](screens/ride.png) [route_verdict](screens/route_verdict.png) [scan](screens/scan.png) [settings](screens/settings.png) [settings_music](screens/settings_music.png) [trips](screens/trips.png)

## E2E `cfdl16` (fake dash `cfdl16`, 45 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.236 s, canvas 800x384 |
| frames | 429 total, 45 keyframes (10% of session 1), avg 43898 B, first frame 0.258 s after 113 |
| pulls | stream 9.53 fps; 114→frame p50 0.59 ms, p95 586.55 ms, max 642.82 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.013 s, max 1.049 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x384, 429 decoded / 429 received, 0 error line(s)  |
| phone identity | phoneUUID=e065cc22-281e-4afa-973e-15635563f9b9, pubkey=sha256:4d752bac4d5d533e, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 22 beats, max gap 2.037 s; ctrl2: 22 beats, max gap 2.043 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 2), link reconnecting (2), ever streaming: True, frames sent 429 (max 429), keyframes 45, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 431, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 431}; engine {"avg_encode_ms": 5.3, "avg_render_ms": 8.5, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 431, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 431, "output_keyframes": 45, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 429, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 431, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 159 lines (`e2e-cfdl16/app-log.txt`)

Screenshots: [app_after.png](e2e-cfdl16/app_after.png), [app_streaming_1.png](e2e-cfdl16/app_streaming_1.png), [app_streaming_2.png](e2e-cfdl16/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-cfdl16/frames/dash_01.jpg), [dash_02.jpg](e2e-cfdl16/frames/dash_02.jpg), [dash_03.jpg](e2e-cfdl16/frames/dash_03.jpg), [dash_04.jpg](e2e-cfdl16/frames/dash_04.jpg), [dash_05.jpg](e2e-cfdl16/frames/dash_05.jpg), [dash_06.jpg](e2e-cfdl16/frames/dash_06.jpg), [dash_07.jpg](e2e-cfdl16/frames/dash_07.jpg), [dash_08.jpg](e2e-cfdl16/frames/dash_08.jpg), [dash_09.jpg](e2e-cfdl16/frames/dash_09.jpg), [dash_10.jpg](e2e-cfdl16/frames/dash_10.jpg), [dash_11.jpg](e2e-cfdl16/frames/dash_11.jpg), [dash_first.png](e2e-cfdl16/frames/dash_first.png), [dash_last.png](e2e-cfdl16/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
19:15:35.722 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:15:37.796 I/LINK: [:10920] sent frame #360 (37404b)
19:15:39.293 I/LINK: hb#8 probed=true video=true framesSent=374 openServers=3 state=streaming pulls/s=9.8
19:15:41.889 I/DUMP: complete: e2e-app.h264 (400 frames)
19:15:44.020 I/LINK: [:10920] sent frame #420 (35103b)
19:15:44.331 I/LINK: hb#9 probed=true video=true framesSent=423 openServers=3 state=streaming pulls/s=9.8
19:15:45.063 I/LINK: [:10922] bike closed
19:15:45.064 I/LINK: [:10922] bike closed
19:15:45.066 I/LINK: [:10921] media closed
19:15:45.067 I/LINK: [:10920] media closed
19:15:45.067 I/VIDEO: media sockets closed → queue flushed
19:15:45.067 I/LINK: [state] reconnecting (1)
19:15:45.067 I/STATE: [state] Link dropped — reconnecting… — attempt 1
19:15:45.067 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
19:15:46.084 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
19:15:46.085 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:15:46.092 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:15:46.875 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
19:15:46.876 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:15:46.876 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:15:48.028 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:15:49.337 I/LINK: hb#10 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=1.0
19:15:50.921 I/LINK: [state] reconnecting (2)
19:15:50.921 I/STATE: [state] Link dropped — reconnecting… — attempt 2
19:15:50.921 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
```
</details>

## E2E `cfdl26` (fake dash `cfdl26`, 30 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.339 s, canvas 800x944 |
| frames | 290 total, 29 keyframes (10% of session 1), avg 45606 B, first frame 0.095 s after 113 |
| pulls | stream 9.66 fps; 114→frame p50 1.31 ms, p95 589.86 ms, max 655.59 ms |
| SPS | profile_idc 66, level_idc 31, 800x944, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.055 s, max 1.679 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x944, 290 decoded / 290 received, 0 error line(s)  |
| phone identity | phoneUUID=d5414c4c-9f80-4328-97a2-d1f0cd5168f4, pubkey=sha256:17a3630cce0442d1, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=128, supportScreenTouch=False |
| heartbeats | ctrl1: 15 beats, max gap 2.039 s; ctrl2: 15 beats, max gap 2.039 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 2), link reconnecting (2), ever streaming: True, frames sent 290 (max 290), keyframes 29, missed pulls 0, profile CFDL26 / MotoPlay Portrait (1000 MT-X), canvas 800x944, dash CFMOTO-805120 sdk=1.1.4; projection {"bitrate": 3375000, "encoded_frames": 291, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 291}; engine {"avg_encode_ms": 8, "avg_render_ms": 12.7, "background_s": 0, "budget_fps": null, "canvas": "800x944", "demotions": 0, "encode_submissions": 291, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 291, "output_keyframes": 29, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 290, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 291, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 162 lines (`e2e-cfdl26/app-log.txt`)

Screenshots: [app_after.png](e2e-cfdl26/app_after.png), [app_streaming_1.png](e2e-cfdl26/app_streaming_1.png), [app_streaming_2.png](e2e-cfdl26/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-cfdl26/frames/dash_01.jpg), [dash_02.jpg](e2e-cfdl26/frames/dash_02.jpg), [dash_03.jpg](e2e-cfdl26/frames/dash_03.jpg), [dash_04.jpg](e2e-cfdl26/frames/dash_04.jpg), [dash_05.jpg](e2e-cfdl26/frames/dash_05.jpg), [dash_06.jpg](e2e-cfdl26/frames/dash_06.jpg), [dash_07.jpg](e2e-cfdl26/frames/dash_07.jpg), [dash_08.jpg](e2e-cfdl26/frames/dash_08.jpg), [dash_09.jpg](e2e-cfdl26/frames/dash_09.jpg), [dash_10.jpg](e2e-cfdl26/frames/dash_10.jpg), [dash_first.png](e2e-cfdl26/frames/dash_first.png), [dash_last.png](e2e-cfdl26/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
19:16:29.879 I/LINK: hb#5 probed=true video=true framesSent=233 openServers=3 state=streaming pulls/s=9.8
19:16:30.253 I/LINK: [:10920] sent frame #240 (29495b)
19:16:34.922 I/LINK: hb#6 probed=true video=true framesSent=280 openServers=3 state=streaming pulls/s=9.4
19:16:35.197 I/LINK: [hb] → PXC CAR_CTRL heartbeat #15
19:16:35.391 I/LINK: [:10922] CFDL26 ctrl 0x10750 (?) len=0 → ack 0x10751 (empty)
19:16:35.421 I/LINK: [hb] → PXC CAR_DATA heartbeat #15
19:16:35.527 I/LINK: [:10922] bike closed
19:16:35.527 I/LINK: [:10922] bike closed
19:16:35.527 I/LINK: [:10920] media closed
19:16:35.528 I/LINK: [:10921] media closed
19:16:35.528 I/VIDEO: media sockets closed → queue flushed
19:16:35.528 I/LINK: [state] reconnecting (1)
19:16:35.528 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
19:16:35.528 I/STATE: [state] Link dropped — reconnecting… — attempt 1
19:16:36.542 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
19:16:36.542 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:16:36.546 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:16:37.296 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
19:16:37.297 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:16:37.297 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:16:39.923 I/LINK: hb#7 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=1.8
19:16:41.298 I/LINK: [state] reconnecting (2)
19:16:41.299 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
19:16:41.299 I/STATE: [state] Link dropped — reconnecting… — attempt 2
19:16:41.354 D/NAV: [speed] maxspeed lookup failed: no internet connection
```
</details>

## E2E `music` (fake dash `cfdl16`, 36 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.278 s, canvas 800x384 |
| frames | 222 total, 34 keyframes (15% of session 1), avg 37130 B, first frame 0.192 s after 113 |
| pulls | stream 6.08 fps; 114→frame p50 1.01 ms, p95 874.33 ms, max 947.34 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.105 s, max 1.927 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x384, 222 decoded / 222 received, 0 error line(s)  |
| phone identity | phoneUUID=1dd189d4-8189-4116-8b40-718ab2c29b26, pubkey=sha256:7d1326261c30e0df, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 18 beats, max gap 2.049 s; ctrl2: 18 beats, max gap 2.048 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 1), link reconnecting (1), ever streaming: True, frames sent 222 (max 222), keyframes 34, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 223, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 218}; engine {"avg_encode_ms": 5.5, "avg_render_ms": 6.4, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 223, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 223, "output_keyframes": 34, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 222, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 218, "repeated_frames": 5, "using_hardware_encoder": null}

App alive after the run: yes; app log: 176 lines (`e2e-music/app-log.txt`)

Screenshots: [app_after.png](e2e-music/app_after.png), [app_streaming_1.png](e2e-music/app_streaming_1.png), [app_streaming_2.png](e2e-music/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-music/frames/dash_01.jpg), [dash_02.jpg](e2e-music/frames/dash_02.jpg), [dash_03.jpg](e2e-music/frames/dash_03.jpg), [dash_04.jpg](e2e-music/frames/dash_04.jpg), [dash_05.jpg](e2e-music/frames/dash_05.jpg), [dash_06.jpg](e2e-music/frames/dash_06.jpg), [dash_07.jpg](e2e-music/frames/dash_07.jpg), [dash_08.jpg](e2e-music/frames/dash_08.jpg), [dash_09.jpg](e2e-music/frames/dash_09.jpg), [dash_10.jpg](e2e-music/frames/dash_10.jpg), [dash_11.jpg](e2e-music/frames/dash_11.jpg), [dash_first.png](e2e-music/frames/dash_first.png), [dash_last.png](e2e-music/frames/dash_last.png), [music_1_map_playing.png](e2e-music/frames/music_1_map_playing.png), [music_2_sheet.png](e2e-music/frames/music_2_sheet.png), [music_3_sheet_next.png](e2e-music/frames/music_3_sheet_next.png), [music_4_sheet_paused.png](e2e-music/frames/music_4_sheet_paused.png), [music_5_map_paused.png](e2e-music/frames/music_5_map_paused.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
19:19:19.805 D/RIDE: [dash] closeSheets
19:19:21.758 I/LINK: hb#6 probed=true video=true framesSent=152 openServers=3 state=streaming pulls/s=4.8
19:19:21.841 I/E2E: frame mark music_5_map_paused = 151
19:19:22.217 I/LINK: [hb] → PXC CAR_CTRL heartbeat #15
19:19:22.482 I/LINK: [hb] → PXC CAR_DATA heartbeat #15
19:19:24.158 I/LINK: [:10920] sent frame #180 (41058b)
19:19:26.368 I/LINK: [CLOCK-LAB] HU_TIME_SYNC → echo
19:19:26.368 I/LINK: [:10922] HU_TIME_SYNC #18 len=45 → ack 0x10601 mode=echo time=2026-12-29 19:19:26.367000000
19:19:26.780 I/LINK: hb#7 probed=true video=true framesSent=201 openServers=3 state=streaming pulls/s=9.8
19:19:28.150 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:19:28.993 I/LINK: [:10922] bike closed
19:19:28.993 I/LINK: [:10921] media closed
19:19:28.993 I/LINK: [:10920] media closed
19:19:28.993 I/LINK: [:10922] bike closed
19:19:28.993 I/VIDEO: media sockets closed → queue flushed
19:19:28.994 I/LINK: [state] reconnecting (1)
19:19:28.994 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
19:19:28.994 I/STATE: [state] Link dropped — reconnecting… — attempt 1
19:19:30.007 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
19:19:30.008 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:19:30.019 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:19:30.771 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
19:19:30.771 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:19:30.771 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:19:31.800 I/LINK: hb#8 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=4.0
```
</details>

## E2E `locked` (fake dash `cfdl16`, 60 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.25 s, canvas 800x384 |
| frames | 410 total, 58 keyframes (14% of session 1), avg 45416 B, first frame 0.102 s after 113 |
| pulls | stream 6.82 fps; 114→frame p50 2.34 ms, p95 619.24 ms, max 756.87 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.043 s, max 1.752 s |
| decode (ffprobe/ffmpeg, strict: `-xerror -err_detect +crccheck+bitstream+buffer+explode`) | decodable: **True**, h264 Constrained Baseline 800x384, 410 decoded / 410 received, 0 error line(s) ; lenient decode clean: True |
| phone identity | phoneUUID=8b90f4e8-5416-4bbe-92a1-15f465031d1f, pubkey=sha256:88e2ee73046d3669, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 30 beats, max gap 2.079 s; ctrl2: 29 beats, max gap 2.105 s |

Findings:

| severity | rule | count | message |
|---|---|---|---|
| info | LOCKED_ONE_VARIANT | 1 | one SPS/PPS variant over the run: both encoders wrote the same SPS/PPS, or no switch happened (the app's `[switch] first … IDR on the wire … (dump frame #k)` lines tell) |

SPS/PPS variants on the wire (one per encoder that fed the dash):

| # | first frame | frames | profile | constraints | level | size | poc | refs | frame_num bits | vui | reorder | picture |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1 | 410 | 66 | 0xE0 | 31 | 800x384 | 0 | 2 | 5 | True | - | [dash_variant_1.png](e2e-locked/frames/dash_variant_1.png) |

SPS #1 `2742e01fa91819063602d4080808c2b5ef7c04` PPS `28de09c8`

Encoder switches checked on the wire (L8 frame = SPS+PPS+IDR of the logged size): vt-hw at #1, vt-sw at #152, vt-hw at #266

One SPS/PPS variant: both encoders wrote the same SPS/PPS (switches verified at #152 and #266).

<details><summary>Lock lines of the app log (25)</summary>

```
19:19:45.940 I/VIDEO: [hold] first IDR 4279b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:19:46.741 I/VIDEO: [vt-list] avc1 encoders: anon-1 name=Dynamically Registered avc1 Video Encoder hw=false
19:19:46.835 I/VIDEO: [own] first IDR 55272b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:19:46.836 I/VIDEO: [switch] first vt-hw IDR on the wire: 55272b (dump frame #1)
19:20:01.922 I/E2E: simulated lock at +15.0s
19:20:01.922 I/APP: scene active → inactive (own UI session, streaming)
19:20:01.937 I/VIDEO: [hold] first IDR 4279b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:20:01.957 I/VIDEO: [own-sw-pre] first IDR 52253b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:20:01.957 I/VIDEO: [bg] pre-warm vt-sw at inactive: create=noErr hw=? probe=IDR 52253b in 12ms
19:20:02.423 I/APP: scene inactive → background (own UI session, streaming)
19:20:02.426 I/VIDEO: [bg] enter: canvas 800x384 policy=vtsw rungs=vt-sw,hold last-live-idr=100490b hold-idrs=2
19:20:02.438 I/VIDEO: [bg] try vt-sw (pre-warmed): create=noErr hw=? probe=IDR 56430b in 8ms sps=ok → accepted
19:20:02.438 I/VIDEO: [switch] vt-hw → vt-sw: gate closed; next frame on the wire is an IDR (dump frame #152)
19:20:02.438 I/VIDEO: background → backgroundSoftware @8fps (encoder vt-sw, 3375kbps)
19:20:02.444 I/VIDEO: [switch] first vt-sw IDR on the wire: 56430b, 0.01s after the switch (dump frame #152)
19:20:12.454 I/VIDEO: [bg] +10s mode=backgroundSoftware enc=vt-sw cap=8fps out=4.0fps pulls=4.0/s served=39 (hold 0, fallback 0, none 0) errs=0 render=5.0ms enc=5.4ms cpu=16% thermal=none lowPower=false q=0
19:20:14.690 I/APP: [lock] 12s locked link=streaming wifi=up pulls=3.5/s dash=backgroundSoftware vt-sw 3.5fps gps=0s heading=0s batt=?% unknown thermal=none lowPower=false
19:20:22.439 I/VIDEO: [bg] +20s mode=backgroundSoftware enc=vt-sw cap=8fps out=4.0fps pulls=4.0/s served=77 (hold 0, fallback 0, none 0) errs=0 render=4.7ms enc=5.1ms cpu=16% thermal=none lowPower=false q=0
19:20:31.915 I/E2E: simulated unlock at +45.0s
19:20:31.915 I/APP: scene background → inactive after 29s (own UI session, streaming)
19:20:31.915 I/APP: scene inactive → active (own UI session, streaming)
19:20:31.938 I/VIDEO: [switch] vt-sw → vt-hw: gate closed; next frame on the wire is an IDR (dump frame #266)
19:20:31.949 I/VIDEO: foreground → hardware encoder, IDR forced (background 29s: vt-sw 114 frames 27 IDR 0 errors enc 5.9ms; hold served 0)
19:20:31.964 I/VIDEO: [own] first IDR 54075b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:20:31.965 I/VIDEO: [switch] first vt-hw IDR on the wire: 54075b, 0.05s after the switch (dump frame #266)
```
</details>

App status (`app-status.json`, last write): phase **reconnecting** (attempt 1), link reconnecting (1), ever streaming: True, frames sent 410 (max 410), keyframes 58, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 411, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 410}; engine {"avg_encode_ms": 3.9, "avg_render_ms": 4.3, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 410, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 411, "output_keyframes": 58, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 410, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 410, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 187 lines (`e2e-locked/app-log.txt`)

Screenshots: [app_after.png](e2e-locked/app_after.png), [app_streaming_1.png](e2e-locked/app_streaming_1.png), [app_streaming_2.png](e2e-locked/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-locked/frames/dash_01.jpg), [dash_02.jpg](e2e-locked/frames/dash_02.jpg), [dash_03.jpg](e2e-locked/frames/dash_03.jpg), [dash_04.jpg](e2e-locked/frames/dash_04.jpg), [dash_05.jpg](e2e-locked/frames/dash_05.jpg), [dash_06.jpg](e2e-locked/frames/dash_06.jpg), [dash_07.jpg](e2e-locked/frames/dash_07.jpg), [dash_08.jpg](e2e-locked/frames/dash_08.jpg), [dash_09.jpg](e2e-locked/frames/dash_09.jpg), [dash_10.jpg](e2e-locked/frames/dash_10.jpg), [dash_first.png](e2e-locked/frames/dash_first.png), [dash_last.png](e2e-locked/frames/dash_last.png), [dash_variant_1.png](e2e-locked/frames/dash_variant_1.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
19:20:31.965 I/VIDEO: [switch] first vt-hw IDR on the wire: 54075b, 0.05s after the switch (dump frame #266)
19:20:34.995 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:20:35.049 I/LINK: [:10920] sent frame #300 (28152b)
19:20:36.355 I/LINK: hb#10 probed=true video=true framesSent=312 openServers=3 state=streaming pulls/s=9.6
19:20:41.217 I/LINK: [:10920] sent frame #360 (14252b)
19:20:41.396 I/LINK: hb#11 probed=true video=true framesSent=361 openServers=3 state=streaming pulls/s=9.8
19:20:45.950 I/DUMP: complete: e2e-app.h264 (400 frames)
19:20:46.401 I/LINK: hb#12 probed=true video=true framesSent=409 openServers=3 state=streaming pulls/s=9.4
19:20:46.909 I/LINK: [hb] → PXC CAR_CTRL heartbeat #30
19:20:46.948 I/LINK: [:10922] bike closed
19:20:46.948 I/LINK: [:10921] media closed
19:20:46.948 I/LINK: [:10922] bike closed
19:20:46.948 I/LINK: [:10920] media closed
19:20:46.948 I/VIDEO: media sockets closed → queue flushed
19:20:46.948 I/LINK: [state] reconnecting (1)
19:20:46.948 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
19:20:46.948 I/STATE: [state] Link dropped — reconnecting… — attempt 1
19:20:47.178 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:20:47.981 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
19:20:47.982 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:20:47.985 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:20:48.738 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
19:20:48.739 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:20:48.739 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:20:51.402 I/LINK: hb#13 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=0.2
```
</details>

## E2E `locked-cpu` (fake dash `cfdl16`, 60 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 1 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.275 s, canvas 800x384 |
| frames | 318 total, 52 keyframes (16% of session 1), avg 43418 B, first frame 0.135 s after 113 |
| pulls | stream 5.3 fps; 114→frame p50 0.9 ms, p95 1352.84 ms, max 1610.31 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.168 s, max 1.633 s |
| decode (ffprobe/ffmpeg, strict: `-xerror -err_detect +crccheck+bitstream+buffer+explode`) | decodable: **True**, h264 Constrained Baseline 800x384, 318 decoded / 318 received, 0 error line(s) ; lenient decode clean: True |
| phone identity | phoneUUID=348d04a5-93df-4599-b2ed-6ddb2bb78cd9, pubkey=sha256:844f702abe892367, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 29 beats, max gap 2.112 s; ctrl2: 29 beats, max gap 2.158 s |

Findings:

| severity | rule | count | message |
|---|---|---|---|
| warning | PULL_SLOW | 7 | 114 answered after 1.61 s (Android gives up at 1.5 s; dash drops at ~9 s) |

SPS/PPS variants on the wire (one per encoder that fed the dash):

| # | first frame | frames | profile | constraints | level | size | poc | refs | frame_num bits | vui | reorder | picture |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1 | 297 | 66 | 0xE0 | 31 | 800x384 | 0 | 2 | 5 | True | - | [dash_variant_1.png](e2e-locked-cpu/frames/dash_variant_1.png) |
| 2 | 154 | 21 | 66 | 0xC0 | 31 | 800x384 | 2 | 1 | 8 | True | 0 | - |

SPS #1 `2742e01fa91819063602d4080808c2b5ef7c04` PPS `28de09c8`

SPS #2 `6742c01f95a0320c69a830303036850aa8` PPS `68ce3c80`

Encoder switches checked on the wire (L8 frame = SPS+PPS+IDR of the logged size): vt-hw at #1, cpu-swift at #154, vt-hw at #175

<details><summary>Lock lines of the app log (23)</summary>

```
19:21:04.034 I/VIDEO: [hold] first IDR 4279b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:21:04.640 I/VIDEO: [vt-list] avc1 encoders: anon-1 name=Dynamically Registered avc1 Video Encoder hw=false
19:21:04.765 I/VIDEO: [own] first IDR 55259b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:21:04.767 I/VIDEO: [switch] first vt-hw IDR on the wire: 55259b (dump frame #1)
19:21:19.856 I/E2E: simulated lock at +15.0s
19:21:19.856 I/APP: scene active → inactive (own UI session, streaming)
19:21:19.870 I/VIDEO: [hold] first IDR 4279b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:21:20.363 I/APP: scene inactive → background (own UI session, streaming)
19:21:20.367 I/VIDEO: [bg] enter: canvas 800x384 policy=cpu rungs=cpu-swift,hold last-live-idr=100460b hold-idrs=2
19:21:21.785 I/VIDEO: [bg] try cpu-swift: configure=ok probe=IDR 49633b in 1415ms sps=ok → accepted
19:21:21.785 I/VIDEO: [switch] vt-hw → cpu-swift: gate closed; next frame on the wire is an IDR (dump frame #154)
19:21:21.785 I/VIDEO: background → backgroundSoftware @8fps (encoder cpu-swift, 3375kbps)
19:21:21.785 I/VIDEO: [switch] first cpu-swift IDR on the wire: 49633b, 0.00s after the switch (dump frame #154)
19:21:32.725 I/VIDEO: [bg] +12s mode=backgroundSoftware enc=cpu-swift cap=8fps out=1.0fps pulls=0.5/s served=10 (hold 0, fallback 0, none 0) errs=0 render=5.6ms enc=1369.7ms cpu=108% thermal=none lowPower=false q=0
19:21:32.776 I/APP: [lock] 12s locked link=streaming wifi=up pulls=1.0/s dash=backgroundSoftware cpu-swift 1.0fps gps=0s heading=0s batt=?% unknown thermal=none lowPower=false
19:21:42.609 I/VIDEO: [bg] +22s mode=backgroundSoftware enc=cpu-swift cap=8fps out=1.0fps pulls=0.5/s served=17 (hold 0, fallback 0, none 0) errs=0 render=5.3ms enc=1398.9ms cpu=108% thermal=none lowPower=false q=0
19:21:49.873 I/E2E: simulated unlock at +45.0s
19:21:49.873 I/APP: scene background → inactive after 30s (own UI session, streaming)
19:21:49.873 I/APP: scene inactive → active (own UI session, streaming)
19:21:49.924 I/VIDEO: [switch] cpu-swift → vt-hw: gate closed; next frame on the wire is an IDR (dump frame #175)
19:21:49.933 I/VIDEO: foreground → hardware encoder, IDR forced (background 30s: cpu-swift 21 frames 21 IDR 0 errors enc 1424.3ms; hold served 0)
19:21:49.948 I/VIDEO: [own] first IDR 54255b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:21:49.950 I/VIDEO: [switch] first vt-hw IDR on the wire: 54255b, 0.03s after the switch (dump frame #175)
```
</details>

App status (`app-status.json`, last write): phase **reconnecting** (attempt 1), link reconnecting (1), ever streaming: True, frames sent 318 (max 318), keyframes 52, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 320, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 319}; engine {"avg_encode_ms": 4.9, "avg_render_ms": 5.4, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 319, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 320, "output_keyframes": 52, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 318, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 319, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 181 lines (`e2e-locked-cpu/app-log.txt`)

Screenshots: [app_after.png](e2e-locked-cpu/app_after.png), [app_streaming_1.png](e2e-locked-cpu/app_streaming_1.png), [app_streaming_2.png](e2e-locked-cpu/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-locked-cpu/frames/dash_01.jpg), [dash_02.jpg](e2e-locked-cpu/frames/dash_02.jpg), [dash_03.jpg](e2e-locked-cpu/frames/dash_03.jpg), [dash_04.jpg](e2e-locked-cpu/frames/dash_04.jpg), [dash_05.jpg](e2e-locked-cpu/frames/dash_05.jpg), [dash_06.jpg](e2e-locked-cpu/frames/dash_06.jpg), [dash_07.jpg](e2e-locked-cpu/frames/dash_07.jpg), [dash_08.jpg](e2e-locked-cpu/frames/dash_08.jpg), [dash_09.jpg](e2e-locked-cpu/frames/dash_09.jpg), [dash_10.jpg](e2e-locked-cpu/frames/dash_10.jpg), [dash_11.jpg](e2e-locked-cpu/frames/dash_11.jpg), [dash_first.png](e2e-locked-cpu/frames/dash_first.png), [dash_variant_1.png](e2e-locked-cpu/frames/dash_variant_1.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
19:21:49.948 I/VIDEO: [own] first IDR 54255b SPS 27 42 e0 1f a9 18 19 06 36 02 d4 08 08 08 c2 b5 ef 7c 04 PPS 28 de 09 c8 — profile 66 constraints 0xE0 level 31 800x384 poc 0 refs 2 frame_num_bits 5 vui=yes reorder=- | pps cavlc deblock_ctrl=1 qp=28
19:21:49.950 I/VIDEO: [switch] first vt-hw IDR on the wire: 54255b, 0.03s after the switch (dump frame #175)
19:21:50.237 I/LINK: [:10920] sent frame #180 (34581b)
19:21:53.330 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:21:54.410 I/LINK: hb#10 probed=true video=true framesSent=218 openServers=3 state=streaming pulls/s=8.8
19:21:56.471 I/LINK: [:10920] sent frame #240 (22536b)
19:21:59.422 I/LINK: hb#11 probed=true video=true framesSent=267 openServers=3 state=streaming pulls/s=9.6
19:22:03.269 I/LINK: [:10920] sent frame #300 (1028b)
19:22:04.426 I/LINK: hb#12 probed=true video=true framesSent=313 openServers=3 state=streaming pulls/s=9.2
19:22:04.718 I/LINK: [:10922] bike closed
19:22:04.718 I/LINK: [:10922] bike closed
19:22:04.718 I/LINK: [:10920] media closed
19:22:04.718 I/LINK: [:10921] media closed
19:22:04.718 I/VIDEO: media sockets closed → queue flushed
19:22:04.718 I/LINK: [state] reconnecting (1)
19:22:04.718 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
19:22:04.719 I/STATE: [state] Link dropped — reconnecting… — attempt 1
19:22:05.569 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:22:05.760 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
19:22:05.761 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:22:05.815 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:22:06.566 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
19:22:06.567 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:22:06.567 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:22:09.432 I/LINK: hb#13 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=1.0
```
</details>

## E2E `reconnect` (fake dash `cfdl16`, 10 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 2 / 2 |
| session 1 | end: completed, handshake 0.266 s, canvas 800x384 |
| frames | 193 total, 10 keyframes (10% of session 1), avg 41694 B, first frame 0.112 s after 113 |
| session 2 | end: completed, handshake 0.238 s, canvas 800x384, 96 frames (10 keyframes), probe at 16.857 s |
| re-probe | 1.017 s after the previous session ended (accepted) |
| pulls | stream 9.65 fps; 114→frame p50 0.74 ms, p95 555.59 ms, max 626.49 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.002 s, max 1.059 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x384, 193 decoded / 193 received, 0 error line(s)  |
| phone identity | phoneUUID=abdb9332-7f2d-4a1b-85f5-3005087d66a3, pubkey=sha256:bb5ff2a9eac00516, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 5 beats, max gap 2.039 s; ctrl2: 5 beats, max gap 2.01 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 2), link reconnecting (2), ever streaming: True, frames sent 193 (max 193), keyframes 20, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 195, "fps": 4, "last_error": null, "mode": "foreground", "rendered_frames": 195}; engine {"avg_encode_ms": 5.9, "avg_render_ms": 5.6, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 195, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 195, "output_keyframes": 21, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 193, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 195, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 211 lines (`e2e-reconnect/app-log.txt`)

Screenshots: [app_after.png](e2e-reconnect/app_after.png), [app_streaming_1.png](e2e-reconnect/app_streaming_1.png), [app_streaming_2.png](e2e-reconnect/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-reconnect/frames/dash_01.jpg), [dash_02.jpg](e2e-reconnect/frames/dash_02.jpg), [dash_03.jpg](e2e-reconnect/frames/dash_03.jpg), [dash_04.jpg](e2e-reconnect/frames/dash_04.jpg), [dash_05.jpg](e2e-reconnect/frames/dash_05.jpg), [dash_06.jpg](e2e-reconnect/frames/dash_06.jpg), [dash_07.jpg](e2e-reconnect/frames/dash_07.jpg), [dash_08.jpg](e2e-reconnect/frames/dash_08.jpg), [dash_09.jpg](e2e-reconnect/frames/dash_09.jpg), [dash_10.jpg](e2e-reconnect/frames/dash_10.jpg), [dash_11.jpg](e2e-reconnect/frames/dash_11.jpg), [dash_first.png](e2e-reconnect/frames/dash_first.png), [dash_last.png](e2e-reconnect/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
19:17:11.853 I/LINK: [hb] → PXC CAR_CTRL heartbeat #2
19:17:12.013 I/LINK: [hb] → PXC CAR_DATA heartbeat #2
19:17:13.857 I/LINK: [hb] → PXC CAR_CTRL heartbeat #3
19:17:14.055 I/LINK: [hb] → PXC CAR_DATA heartbeat #3
19:17:14.757 I/LINK: [:10920] sent frame #60 (101109b, key)
19:17:15.800 I/LINK: hb#4 probed=true video=true framesSent=69 openServers=3 state=streaming pulls/s=9.2
19:17:18.227 I/LINK: [:10922] bike closed
19:17:18.228 I/LINK: [:10921] media closed
19:17:18.228 I/LINK: [:10922] bike closed
19:17:18.228 I/LINK: [:10920] media closed
19:17:18.229 I/VIDEO: media sockets closed → queue flushed
19:17:18.229 I/LINK: [state] reconnecting (1)
19:17:18.229 I/STATE: [state] Link dropped — reconnecting… — attempt 1
19:17:18.229 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
19:17:19.242 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
19:17:19.243 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:17:19.250 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:17:20.013 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
19:17:20.013 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:17:20.014 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:17:20.027 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:17:20.803 I/LINK: hb#5 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=5.2
19:17:24.041 I/LINK: [state] reconnecting (2)
19:17:24.042 I/STATE: [state] Link dropped — reconnecting… — attempt 2
19:17:24.042 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
```
</details>

## E2E `stall` (fake dash `cfdl16`, 6 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 2 / 2 |
| session 1 | end: phone closed mctrl (EOF), handshake 0.425 s, canvas 800x384 |
| frames | 118 total, 6 keyframes (10% of session 1), avg 40696 B, first frame 0.197 s after 113 |
| session 2 | end: completed, handshake 0.221 s, canvas 800x384, 61 frames (7 keyframes), probe at 21.403 s |
| re-probe | 1.003 s after the previous session ended (accepted) |
| pulls | stream 9.47 fps; 114→frame p50 0.62 ms, p95 558.83 ms, max 590.09 ms |
| SPS | profile_idc 66, level_idc 31, 800x384, reorder None, refs 2, vui fps None |
| IDR interval | mean 0.982 s, max 1.045 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 800x384, 118 decoded / 118 received, 0 error line(s)  |
| phone identity | phoneUUID=5b38079f-9c47-429a-88a8-ba56ea1a25d9, pubkey=sha256:718c4039d5a3c325, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=0, supportScreenTouch=False |
| heartbeats | ctrl1: 7 beats, max gap 2.032 s; ctrl2: 7 beats, max gap 2.037 s |

Findings:

| severity | rule | count | message |
|---|---|---|---|
| info | WATCHDOG | 1 | the phone dropped every socket 8.18 s after the last frame (watchdog > 8 s, 5 s tick) |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 1), link reconnecting (1), ever streaming: True, frames sent 118 (max 118), keyframes 13, missed pulls 0, profile CFDL16 / legacy (BIKE A), canvas 800x384, dash CFDL16-6GUV sdk=0.9.29.1; projection {"bitrate": 3375000, "encoded_frames": 121, "fps": 3, "last_error": null, "mode": "foreground", "rendered_frames": 121}; engine {"avg_encode_ms": 5.8, "avg_render_ms": 5.4, "background_s": 0, "budget_fps": null, "canvas": "800x384", "demotions": 0, "encode_submissions": 121, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 121, "output_keyframes": 14, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 118, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 121, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 211 lines (`e2e-stall/app-log.txt`)

Screenshots: [app_after.png](e2e-stall/app_after.png), [app_streaming_1.png](e2e-stall/app_streaming_1.png), [app_streaming_2.png](e2e-stall/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-stall/frames/dash_01.jpg), [dash_02.jpg](e2e-stall/frames/dash_02.jpg), [dash_03.jpg](e2e-stall/frames/dash_03.jpg), [dash_04.jpg](e2e-stall/frames/dash_04.jpg), [dash_05.jpg](e2e-stall/frames/dash_05.jpg), [dash_06.jpg](e2e-stall/frames/dash_06.jpg), [dash_07.jpg](e2e-stall/frames/dash_07.jpg), [dash_08.jpg](e2e-stall/frames/dash_08.jpg), [dash_09.jpg](e2e-stall/frames/dash_09.jpg), [dash_10.jpg](e2e-stall/frames/dash_10.jpg), [dash_11.jpg](e2e-stall/frames/dash_11.jpg), [dash_first.png](e2e-stall/frames/dash_first.png), [dash_last.png](e2e-stall/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
19:17:56.164 I/LINK: [hb] → PXC CAR_DATA heartbeat #1
19:17:57.783 I/LINK: hb#4 probed=true video=true framesSent=32 openServers=3 state=streaming pulls/s=6.4
19:17:58.024 I/LINK: [hb] → PXC CAR_CTRL heartbeat #2
19:17:58.176 I/LINK: [hb] → PXC CAR_DATA heartbeat #2
19:18:00.039 I/LINK: [hb] → PXC CAR_CTRL heartbeat #3
19:18:00.144 I/LINK: [:10920] sent frame #60 (2039b)
19:18:00.180 I/LINK: [hb] → PXC CAR_DATA heartbeat #3
19:18:00.773 I/LINK: [:10922] bike closed
19:18:00.773 I/LINK: [:10922] bike closed
19:18:00.773 I/LINK: [:10920] media closed
19:18:00.773 I/LINK: [:10921] media closed
19:18:00.774 I/VIDEO: media sockets closed → queue flushed
19:18:00.774 I/LINK: [state] reconnecting (1)
19:18:00.774 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
19:18:00.774 I/STATE: [state] Link dropped — reconnecting… — attempt 1
19:18:01.781 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
19:18:01.782 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:18:01.787 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:18:02.020 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:18:02.547 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
19:18:02.548 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:18:02.548 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:18:02.797 I/LINK: hb#5 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=5.6
19:18:06.630 I/LINK: [state] reconnecting (2)
19:18:06.631 I/LINK: [reconnect] link lost — re-probing (attempt 2/20) in 1500ms
```
</details>

## E2E `touch` (fake dash `mt800`, 15 s streaming)

**PASS**


| | |
|---|---|
| fakedash result | **PASS** (goal reached: True) — 0 violation(s), 0 warning(s) |
| probes / sessions | 1 / 1 |
| session 1 | end: completed, handshake 0.276 s, canvas 1280x576 |
| frames | 157 total, 15 keyframes (9% of session 1), avg 26053 B, first frame 0.099 s after 113 |
| pulls | stream 10.25 fps; 114→frame p50 0.59 ms, p95 551.17 ms, max 607.63 ms |
| SPS | profile_idc 66, level_idc 31, 1280x576, reorder None, refs 2, vui fps None |
| IDR interval | mean 1.022 s, max 1.081 s |
| decode (ffprobe/ffmpeg) | decodable: **True**, h264 Constrained Baseline 1280x576, 157 decoded / 157 received, 0 error line(s)  |
| phone identity | phoneUUID=5e8a0255-142b-4da7-90d1-5111bd020f86, pubkey=sha256:8b14c808037a21f9, phoneBrand=Apple, phoneModel=iPhone17,3, phoneOsVersion=35, supportFunction=128, supportScreenTouch=True |
| heartbeats | ctrl1: 7 beats, max gap 2.02 s; ctrl2: 7 beats, max gap 2.033 s |

App status (`app-status.json`, last write): phase **reconnecting** (attempt 1), link reconnecting (1), ever streaming: True, frames sent 157 (max 157), keyframes 15, missed pulls 0, profile CFDL26 / MotoPlay Landscape (800MT), canvas 1280x576, dash CFMOTO1565 sdk=1.1.2; projection {"bitrate": 3375000, "encoded_frames": 158, "fps": 0, "last_error": null, "mode": "foreground", "rendered_frames": 158}; engine {"avg_encode_ms": 7.6, "avg_render_ms": 12.9, "background_s": 0, "budget_fps": null, "canvas": "1280x576", "demotions": 0, "encode_submissions": 158, "encoder": "vt-hw", "encoder_errors": 0, "fallback_keyframes_served": 0, "gated_drops": 0, "hold_frames_served": 0, "mode": "foreground", "output_fps": 0, "output_frames": 158, "output_keyframes": 16, "pool_exhausted": 0, "pull_rate": 0, "pulls_served": 157, "pulls_unanswered": 0, "queue_overflows": 0, "rendered_frames": 158, "repeated_frames": 0, "using_hardware_encoder": null}

App alive after the run: yes; app log: 166 lines (`e2e-touch/app-log.txt`)

Screenshots: [app_after.png](e2e-touch/app_after.png), [app_streaming_1.png](e2e-touch/app_streaming_1.png), [app_streaming_2.png](e2e-touch/app_streaming_2.png)

Decoded frames: [dash_01.jpg](e2e-touch/frames/dash_01.jpg), [dash_02.jpg](e2e-touch/frames/dash_02.jpg), [dash_03.jpg](e2e-touch/frames/dash_03.jpg), [dash_04.jpg](e2e-touch/frames/dash_04.jpg), [dash_05.jpg](e2e-touch/frames/dash_05.jpg), [dash_06.jpg](e2e-touch/frames/dash_06.jpg), [dash_07.jpg](e2e-touch/frames/dash_07.jpg), [dash_08.jpg](e2e-touch/frames/dash_08.jpg), [dash_09.jpg](e2e-touch/frames/dash_09.jpg), [dash_10.jpg](e2e-touch/frames/dash_10.jpg), [dash_11.jpg](e2e-touch/frames/dash_11.jpg), [dash_first.png](e2e-touch/frames/dash_first.png), [dash_last.png](e2e-touch/frames/dash_last.png)

The app-side wire dump (`e2e-app.h264`) decodes to the very same first picture as the dash side.

<details><summary>App log tail</summary>

```
19:18:21.828 I/LINK: hb#1 probed=true video=true framesSent=53 openServers=3 state=streaming pulls/s=10.6
19:18:22.705 I/LINK: [:10920] sent frame #60 (1848b)
19:18:23.070 I/LINK: [hb] → PXC CAR_CTRL heartbeat #3
19:18:23.256 I/LINK: [hb] → PXC CAR_DATA heartbeat #3
19:18:23.332 I/LINK: [:10922] CFDL26 ctrl 0x10750 (?) len=0 → ack 0x10751 (empty)
19:18:26.837 I/LINK: hb#2 probed=true video=true framesSent=101 openServers=3 state=streaming pulls/s=9.6
19:18:28.846 I/LINK: [:10920] sent frame #120 (3055b)
19:18:28.949 D/NAV: [speed] maxspeed lookup failed: no internet connection
19:18:29.337 I/LINK: [:10922] CFDL26 ctrl 0x10750 (?) len=0 → ack 0x10751 (empty)
19:18:31.844 I/LINK: hb#3 probed=true video=true framesSent=149 openServers=3 state=streaming pulls/s=9.6
19:18:32.794 I/LINK: [:10921] media closed
19:18:32.794 I/LINK: [:10922] bike closed
19:18:32.794 I/LINK: [:10922] bike closed
19:18:32.794 I/LINK: [:10920] media closed
19:18:32.794 I/VIDEO: media sockets closed → queue flushed
19:18:32.794 I/LINK: [state] reconnecting (1)
19:18:32.795 I/LINK: [reconnect] link lost — re-probing (attempt 1/20) in 1000ms
19:18:32.795 I/STATE: [state] Link dropped — reconnecting… — attempt 1
19:18:33.800 I/LINK: [PROBE] connect #1 -> 127.0.0.1:10930
19:18:33.800 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:18:33.806 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:18:34.573 I/LINK: [PROBE] connect #2 -> 127.0.0.1:10930
19:18:34.574 D/NET: connect 127.0.0.1:10930 unbound (loopback destination) failed: ECONNREFUSED (Connection refused) (SO_ERROR) after 0 ms
19:18:34.574 I/LINK: [PROBE] failed: transport failure: ECONNREFUSED: connection refused (127.0.0.1:10930)
19:18:36.846 I/LINK: hb#4 probed=false video=false framesSent=0 openServers=3 state=reconnecting (1) pulls/s=1.6
```
</details>

PNGs quantized with pngquant: 89.5 MB → 24.6 MB.

(96 optional file(s) dropped to stay under 14 MB)

Total artifact size: 16.9 MB
