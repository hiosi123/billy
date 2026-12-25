# 구글 플레이 출시 준비

- 스토어 소개 글: [store_listing.md](store_listing.md)
- 콘솔 설문 답안: [console_answers.md](console_answers.md)
- 패키지 이름: `com.billy.building` (출시 후 바꿀 수 없음)

## 출시 전에 끝낼 것
- [ ] Claude의 [개인정보 설정](https://claude.ai/settings/data-privacy-controls)에서 모델 개선에 데이터 쓰기 끄기. 개인정보처리방침에 「학습에 쓰지 않는다」고 적었다.
- [ ] Railway 서버 지역 확인. 방침에 미국으로 적었다.
- [ ] 사진 저장소(S3) 비공개로 바꾸기. 먼저 서버 키에 `s3:GetObject` 권한이 있는지 확인한다.
- [ ] 서버 키에 `s3:DeleteObject` 권한 주기. 없으면 앱에서 지운 사진이 저장소에 남는다.
- [ ] 관리자 비밀번호가 예시 값(`1234`)이 아닌지 확인. 이 저장소는 공개다.
- [ ] 심사용 매니저 계정과 시험용 건물 만들기
- [ ] 실제 안드로이드 폰에서 로그인, 사진 올리기, 엑셀 저장 확인
- [x] 스크린샷과 대표 이미지 만들기 (화면이 또 바뀌면 다시 찍기)

## 앱 번들 만들기
업로드 키(`billy_frontend/android/upload-keystore.jks`)와 `key.properties`가 있는 컴퓨터에서 만든다. 둘 다 git에 올리지 않는다.
키가 없으면 빌드는 되지만 디버그 키로 서명돼 플레이에 올릴 수 없다.

```bash
cd billy_frontend
flutter build appbundle --release \
  --dart-define=API_BASE_URL=https://billy-backend.up.railway.app/api/v1
```
결과: `build/app/outputs/bundle/release/app-release.aab`

다음 버전을 올릴 때는 `pubspec.yaml`의 `version`에서 `+` 뒤 숫자를 늘린다.

## 12명 테스트
2023년 11월 13일 뒤에 만든 개인 계정은 **앱마다** 비공개 테스트가 필요하다. 12명이 14일 동안 계속 참여해야 프로덕션을 신청할 수 있다
([구글 안내](https://support.google.com/googleplay/android-developer/answer/14151465)).
