V8 제휴 상담·실적 연동 (배포 전 준비본)

구조: 택시 홈페이지 → 택시 프로젝트 Edge Function taxi-affiliate → 우리통신마트 Supabase 별도 제휴 테이블 → 기사님 집계 및 중앙 관리자.
기존 V7 예약 코드/스위치 유지. 제휴 서비스는 ON/OFF 대상 아님. 인터넷·TV만 접수하며 휴대폰은 준비 중.
중앙 프로젝트의 기존 상담 테이블은 수정하지 않음. 별도의 affiliate-admin.html에서 제휴 접수·상태·확정 수익·지급 상태를 관리. 기존 관리자와 통합하려면 최신 소스 필요.

1. 우리통신마트 Supabase (택시 프로젝트 아님) SQL Editor에서 central/migration-affiliate.sql 실행.
2. 우리통신마트 Authentication → Users에서 실제 운영 관리자 UID 확인. 아래 SQL을 UUID로 교체하여 실행.
   insert into public.syon_affiliate_admins(uid) values ('관리자 UUID') on conflict do nothing;
3. 택시 Supabase Edge Functions → taxi-affiliate 함수 생성. edge/index.ts를 배포. Verify JWT gateway OFF (공개 상담 접수 때문에 필요). 기사 실적은 함수 내에서 JWT 및 taxi_is_admin 확인. Secrets에 AFFILIATE_CENTRAL_URL(우리통신마트 URL), AFFILIATE_CENTRAL_SERVICE_KEY(우리통신마트 legacy service_role 또는 secret key)를 설정. 비밀 키는 채팅, GitHub, 브라우저 코드에 넣지 말 것. 서버에만 저장. 이 키는 중앙 DB의 강한 권한을 가진다. 향후 별도 중앙 게이트웨이 및 제한 키로 분리 권장.
4. central/affiliate-admin.html을 우리통신마트 관리용 웹 경로에 추가. 기존 관리자 파일 덮어쓰기 금지. 페이지에서 중앙 프로젝트 URL, anon 공개 키, 실제 관리자 계정으로 로그인.
5. 개인정보 수집·이용 고지에서 실제 개인정보처리방침 URL, 보유 기간, 담당자 정보, 제휴 실적 이용 목적을 확인·수정하고, 서버 보존/삭제 정책을 결정한 뒤 활성화. 신규 파트너는 기본 비활성으로 저장됨. 승인 전 실고객 접수 금지. 테스트 전 운영자 동의 후 다음 SQL 실행:
   update public.syon_affiliate_partners set enabled=true where code='SYON-TAXI-001';
6. taxi/index.html, app.js, affiliate.html 세 파일만 기존 택시 GitHub에 교체. 기존 config.js, 이미지, push.js, sw.js 유지.
7. 테스트: 인터넷 상담 신청 → 중앙 관리자 1건 접수 → 기사 관리자 누적 상담 1건 증가 → 가입 완료/수익 입력 → 기사 실적 반영 → 지급 완료 반영. 실제 개인정보 대신 테스트 데이터 사용. 회원 및 기사 로그인 권한, 비인가 실적 차단, 휴대폰 접수 차단, 기존 예약과 푸시 확인. 접수 완료 메시지는 DB 성공 후에만 표시.

주의: 서버별 설정 및 실제 연동 테스트는 미완료. 중앙 SQL의 새 테이블/RPC는 기존 스키마와 별도. 상담 집계는 취소 포함 총 접수 건수, 가입 완료는 현재 완료 상태, 수익은 관리자가 확인한 금액. 수익률 자동 산정/월별 집계/메일 알림은 아직 구현하지 않음. 공개 접수는 전화번호 기준 15분 3건, 제휴코드 기준 24시간 100건 제한; 공개 접수 악용 방지를 위해 운영 규모 확대 전 CAPTCHA 등 추가 필요. 현재 단일 기사 프로젝트 전용, 여러 기사 확장 시 기사-제휴코드 권한 매핑 필요.
