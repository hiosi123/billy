# 앱스토어 출시 준비

2026-12-26(KST)에 App Store Connect를 눈으로 확인한 상태다. 아무것도 바꾸거나 제출하지 않았다.

| 항목 | 상태 |
|---|---|
| 앱 등록 | 있음. `Billy - 건물 관리비`, `com.billy.building`, 버전 1.0 「제출 준비 중」 |
| 빌드 | TestFlight에 1.1.0 (2) 하나. 11월에 만든 예전 화면이라 새로 올려야 한다. 버전 1.0에는 아직 연결되지 않음 |
| 설명, 키워드, 지원 URL, 저작권, 부제, 카테고리 | 비어 있음 |
| 개인정보처리방침 URL, 개인정보 답변 | 비어 있음 |
| 가격, 판매 국가 | 비어 있음 |

## 남은 일
- [ ] 화면 수정이 끝난 코드로 새 빌드 올리기. 스토어 버전 번호를 빌드(1.1.0 이상)와 맞춘다. Xcode 26 이상이 필요하다 ([애플 안내](https://developer.apple.com/news/upcoming-requirements/?id=04282026a)).
- [x] 사진을 처음 올릴 때 Anthropic의 AI로 보낸다고 알리고 동의받는 창(`photo_consent.dart`). 심사 지침 [5.1.2(i)](https://developer.apple.com/app-store/review/guidelines/)가 외부 AI에 개인정보를 보내기 전에 명확히 알리고 허락받도록 한다.
- [x] 새 화면 스크린샷 5장, 1290 × 2796 (프로젝트 파일 `billy-store/앱스토어`)
- [ ] 설명은 [../play_store/store_listing.md](../play_store/store_listing.md)의 글을 쓴다. 예전 초안의 AI 사진 문구는 쓰지 않는다.
- [ ] 심사용 매니저 계정과 시험용 건물. 비밀번호는 콘솔에만 적는다.
- [ ] 개인정보 답변. 아래 표를 쓴다.
- [ ] 판매 국가는 대한민국만. 콘솔이 중국 본토 배포에는 추가 서류를 요구한다.

- 지원 URL: `https://billy-building.up.railway.app/support.html`
- 개인정보처리방침 URL: `https://billy-building.up.railway.app/privacy.html`

## 개인정보 답변
모두 「앱 기능」 목적, 사용자와 연결됨, 추적 안 함.

| 데이터 | 해당하는 것 |
|---|---|
| 연락처 정보 > 이름, 실제 주소 | 소유자와 입주자 이름, 건물 주소 |
| 금융 정보 > 결제 정보, 기타 금융 정보 | 입금 계좌, 청구액과 입금액 |
| 사용자 콘텐츠 > 사진, 기타 | 고지서와 검침표 사진, 검침값과 메모 |
| 식별자 > 사용자 ID | 로그인 아이디 |
