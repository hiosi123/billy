# Play Console 답안

구글 규정은 2026-12-25에 확인했다. 콘솔 화면의 질문이 다르면 화면을 따른다.

## 데이터 보안
근거: [데이터 보안 양식 안내](https://support.google.com/googleplay/android-developer/answer/10787469)

- 사용자 데이터를 수집하나요: **예**
- 전송 중 모든 데이터가 암호화되나요: **예** (HTTPS)
- 사용자가 삭제를 요청할 수 있나요: **예**
- 계정 삭제 주소: `https://billy-building.up.railway.app/delete-account.html`

| 데이터 유형 | 수집 | 공유 | 필수 여부 | 목적 | 해당하는 것 |
|---|---|---|---|---|---|
| 개인 정보 > 이름 | 예 | 아니요 | 필수 | 앱 기능 | 건물 소유자, 입주자 이름 |
| 개인 정보 > 사용자 ID | 예 | 아니요 | 필수 | 앱 기능, 계정 관리 | 로그인 아이디 |
| 개인 정보 > 주소 | 예 | 아니요 | 필수 | 앱 기능 | 건물 주소 |
| 금융 정보 > 사용자 결제 정보 | 예 | 아니요 | 선택 | 앱 기능 | 명세서의 입금 계좌 |
| 금융 정보 > 기타 금융 정보 | 예 | 아니요 | 필수 | 앱 기능 | 청구액, 입금액 |
| 사진 및 동영상 > 사진 | 예 | 아니요 | 선택 | 앱 기능 | 고지서, 검침표, 계량기 사진 |
| 앱 활동 > 기타 사용자 제작 콘텐츠 | 예 | 아니요 | 선택 | 앱 기능 | 메모, 안내 문구 |

- 「일시적으로 처리」는 모두 **아니요**. 사진도 보관한다.
- 공유가 「아니요」인 까닭: Railway, AWS, Anthropic은 우리 대신 처리하는 업체라 구글 기준의 「공유」가 아니다.
- 위치, 연락처, 기기 ID, 진단 정보, 광고: 없음.

## 앱 액세스 권한 (심사용 계정)
로그인이 있는 앱이라 심사 담당자가 쓸 계정이 필요하다. 영어로 적고, 언제 어디서나 로그인돼야 한다
([요구사항](https://support.google.com/googleplay/android-developer/answer/15748846)).

- **관리자 계정을 주지 않는다.** 관리자는 모든 건물을 본다. 시험용 건물 하나만 볼 수 있는 매니저 계정을 새로 만든다.
- 아이디와 비밀번호는 콘솔에만 적고 이 저장소(공개)에는 적지 않는다.

안내 문구:
```
Sign in with the ID and password provided. No 2-step verification is used.
Accounts are created by the operator, so there is no sign-up screen in the app.
The account opens one demo building with sample data. All names are fictional.
To test: open the current month, enter meter readings and bill amounts, then confirm to create statements.
To delete the account: Settings > 내 계정 (My account) > 계정 삭제 (Delete account).
```

## 나머지 설문
| 항목 | 답 |
|---|---|
| 광고 | 없음 |
| 타겟 연령 | 만 18세 이상 |
| 콘텐츠 등급 | 유틸리티/생산성. 폭력, 성적 내용, 도박, 이용자 간 대화 모두 없음 |
| 금융 기능 | 없음 (계좌는 글자로 인쇄만 하고 결제나 송금은 하지 않음) |
| 정부 앱, 뉴스 앱, 건강 앱 | 아님 |
