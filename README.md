# HeartOfYasu

## Supabase + 구글 로그인 설정
1. Supabase 프로젝트를 만들고 SQL Editor에서 `supabase/schema.sql`, `supabase/ranking.sql` 실행
2. Google Cloud의 Google Auth Platform → Clients 에서 "웹 애플리케이션" OAuth 클라이언트 생성
   - 승인된 JavaScript 원본: `https://cyantr09.github.io`
   - 승인된 리디렉션 URI: Supabase의 Google 제공자 설정 화면에 표시되는 Callback URL
3. Supabase → Authentication 의 Google 제공자를 켜고 Client ID / Client Secret 입력
4. Supabase → Authentication → URL Configuration
   - Site URL과 Redirect URLs: `https://cyantr09.github.io/HeartOfYasu/`
5. `config.js`에 Project URL과 publishable 키 입력

secret / service_role 키와 Client Secret은 저장소에 올리지 않습니다.

## 참고
게임이 브라우저에서 돌아가므로 저장 기록은 사용자가 조작할 수 있습니다. 랭킹·보상에 쓰려면 서버 검증이 필요합니다.
