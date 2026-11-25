class_name AdService
extends RefCounted
## Rewarded-ad gateway (M3).
## NOTE — clearly-labeled test stand-in, never a fake real ad:
## the Poing Studios AdMob plugin is NOT installed in this project,
## and real AdMob cannot run in a Godot web export at all. Until the
## real plugin is wired into a native mobile build, the button and the
## dialog say "웹 테스트용" / "테스트 광고" and explain that no real
## ad is shown and the bead is granted as a test. When the real plugin
## lands (M3 mobile work), real_ads_available() flips to true and the
## lobby swaps this stand-in for a real rewarded-ad call.

static func real_ads_available() -> bool:
	return false


static func ad_button_text() -> String:
	return "광고 보고 구슬 +1 (웹 테스트용)"


static func test_dialog_title() -> String:
	return "테스트 광고"


static func test_dialog_body() -> String:
	return "웹 빌드에서는 실제 AdMob 광고를 실행할 수 없습니다. 이것은 테스트용 버튼으로, 실제 광고 없이 구슬 +1을 지급합니다. 정식 모바일 빌드에서는 실제 보상형 광고가 연결됩니다."
