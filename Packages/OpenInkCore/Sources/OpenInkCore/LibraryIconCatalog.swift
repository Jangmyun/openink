import Foundation

/// The SF Symbols offered as folder icons, by category, each with Korean and
/// English search words. Names are symbols that exist on iOS 18 and later.
public enum LibraryIconCatalog {
    public struct Entry: Hashable, Sendable {
        /// The SF Symbol name.
        public let symbol: String
        /// Search words, Korean and English, separated by spaces.
        public let keywords: String

        /// Whether the symbol's name or any of its words contains `query`
        /// (case- and width-insensitive). An empty query matches everything.
        public func matches(_ query: String) -> Bool {
            let query = query.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { return true }
            return symbol.localizedStandardContains(query) || keywords.localizedStandardContains(query)
        }
    }

    public enum Category: String, CaseIterable, Sendable {
        case school, work, home, travel, hobbies, health, money, symbols
    }

    public static let entries: [(category: Category, items: [Entry])] = [
        (.school, list([
            ("book.closed", "책 공책 노트 book notebook"),
            ("books.vertical", "책장 도서관 책들 library books"),
            ("character.book.closed", "사전 언어 국어 dictionary language"),
            ("graduationcap", "졸업 학교 대학 학위 school university graduation"),
            ("backpack", "가방 책가방 학교 backpack school bag"),
            ("studentdesk", "책상 수업 교실 class desk classroom"),
            ("pencil", "연필 필기 쓰기 pencil write"),
            ("pencil.and.ruler", "자 연필 제도 설계 ruler drafting"),
            ("ruler", "자 측정 길이 ruler measure"),
            ("function", "함수 수학 math function"),
            ("sum", "합 시그마 수학 sum sigma math"),
            ("x.squareroot", "제곱근 루트 수학 square root math"),
            ("percent", "퍼센트 백분율 확률 percent"),
            ("atom", "원자 물리 과학 atom physics science"),
            ("flask", "플라스크 화학 실험 flask chemistry lab"),
            ("testtube.2", "시험관 화학 실험 test tube chemistry"),
            ("leaf", "잎 생물 자연 식물 leaf biology nature"),
            ("globe.asia.australia", "지구 지리 세계 아시아 globe geography world"),
            ("textformat.abc", "영어 알파벳 외국어 english alphabet abc"),
            ("music.note", "음악 음표 music note"),
            ("paintpalette", "미술 팔레트 그림 art palette painting"),
            ("building.columns", "역사 박물관 은행 history museum bank"),
            ("brain.head.profile", "심리 생각 철학 psychology thinking"),
            ("lightbulb", "아이디어 전구 생각 idea lightbulb"),
            ("list.bullet.clipboard", "숙제 과제 체크 homework assignment"),
            ("doc.text", "문서 리포트 보고서 document report"),
        ])),
        (.work, list([
            ("briefcase", "업무 회사 일 직장 work job briefcase"),
            ("building.2", "회사 사무실 빌딩 office company building"),
            ("person.2", "회의 미팅 사람 meeting people"),
            ("person.3", "팀 그룹 모임 team group"),
            ("calendar", "일정 달력 캘린더 calendar schedule"),
            ("clock", "시간 시계 time clock"),
            ("chart.bar", "차트 통계 막대 chart statistics bar"),
            ("chart.pie", "파이 차트 비율 pie chart"),
            ("chart.line.uptrend.xyaxis", "성장 실적 추세 growth trend"),
            ("tray.full", "받은 편지함 보관함 inbox tray"),
            ("folder", "폴더 파일 folder files"),
            ("envelope", "메일 편지 이메일 mail letter email"),
            ("phone", "전화 통화 phone call"),
            ("laptopcomputer", "노트북 컴퓨터 laptop computer"),
            ("keyboard", "키보드 타자 keyboard typing"),
            ("terminal", "터미널 코딩 개발 terminal coding"),
            ("chevron.left.forwardslash.chevron.right", "코드 개발 프로그래밍 code programming"),
            ("hammer", "망치 도구 만들기 hammer tools build"),
            ("wrench.and.screwdriver", "수리 공구 설정 repair tools"),
            ("signature", "서명 계약 사인 signature contract"),
            ("checklist", "할 일 체크리스트 목록 todo checklist"),
            ("target", "목표 과녁 goal target"),
            ("flag", "깃발 목표 마일스톤 flag milestone"),
            ("megaphone", "공지 홍보 마케팅 announcement marketing"),
        ])),
        (.home, list([
            ("house", "집 가정 home house"),
            ("bed.double", "침실 침대 잠 bedroom bed sleep"),
            ("sofa", "거실 소파 가구 living room sofa furniture"),
            ("fork.knife", "음식 식당 요리 맛집 food restaurant cooking"),
            ("cup.and.saucer", "카페 커피 차 cafe coffee tea"),
            ("refrigerator", "냉장고 주방 부엌 fridge kitchen"),
            ("cart", "장보기 쇼핑 마트 groceries shopping cart"),
            ("bag", "쇼핑 가방 shopping bag"),
            ("gift", "선물 gift present"),
            ("washer", "빨래 세탁 집안일 laundry chores"),
            ("key", "열쇠 비밀번호 key password"),
            ("pawprint", "반려동물 강아지 고양이 pet dog cat"),
            ("tree", "나무 정원 식물 tree garden plant"),
            ("figure.and.child.holdinghands", "가족 아이 육아 family child parenting"),
            ("heart", "사랑 하트 좋아하는 love heart"),
            ("birthday.cake", "생일 케이크 기념일 birthday cake anniversary"),
            ("party.popper", "파티 축하 이벤트 party celebration"),
        ])),
        (.travel, list([
            ("airplane", "비행기 여행 항공 airplane flight travel"),
            ("car", "자동차 운전 드라이브 car drive"),
            ("bus", "버스 교통 bus transit"),
            ("tram", "기차 지하철 전철 train subway tram"),
            ("bicycle", "자전거 라이딩 bicycle bike"),
            ("ferry", "배 여객선 ferry boat"),
            ("map", "지도 길 map"),
            ("mappin.and.ellipse", "장소 위치 핀 place location pin"),
            ("suitcase", "여행 가방 캐리어 suitcase luggage"),
            ("tent", "캠핑 텐트 camping tent"),
            ("mountain.2", "산 등산 하이킹 mountain hiking"),
            ("beach.umbrella", "해변 바다 휴가 beach vacation"),
            ("sun.max", "해 여름 맑음 sun summer"),
            ("snowflake", "눈 겨울 snow winter"),
            ("camera", "사진 카메라 photo camera"),
            ("ticket", "티켓 공연 입장권 ticket"),
            ("globe.americas", "세계 해외 world abroad"),
        ])),
        (.hobbies, list([
            ("paintbrush", "그림 붓 페인팅 painting brush"),
            ("pencil.and.scribble", "드로잉 낙서 스케치 drawing sketch doodle"),
            ("music.note.list", "플레이리스트 음악 목록 playlist"),
            ("guitars", "기타 악기 guitar instrument"),
            ("pianokeys", "피아노 건반 piano keys"),
            ("headphones", "헤드폰 음악 감상 headphones listening"),
            ("film", "영화 필름 movie film"),
            ("tv", "드라마 텔레비전 TV show"),
            ("gamecontroller", "게임 게임기 game controller"),
            ("puzzlepiece", "퍼즐 조각 puzzle"),
            ("dice", "주사위 보드게임 dice board game"),
            ("theatermasks", "연극 공연 뮤지컬 theater musical"),
            ("photo", "사진 앨범 photo album"),
            ("scissors", "가위 공예 만들기 scissors crafts"),
            ("sparkles", "반짝 특별 꾸미기 sparkles special"),
            ("star", "별 즐겨찾기 star favorite"),
            ("soccerball", "축구 공 soccer football"),
            ("basketball", "농구 basketball"),
            ("tennis.racket", "테니스 라켓 tennis"),
        ])),
        (.health, list([
            ("heart.text.square", "건강 기록 health record"),
            ("cross.case", "구급 의료 응급 first aid medical"),
            ("pills", "약 복용 pills medicine"),
            ("stethoscope", "병원 진료 의사 hospital doctor"),
            ("figure.run", "달리기 러닝 운동 running exercise"),
            ("figure.walk", "걷기 산책 walking"),
            ("dumbbell", "운동 헬스 근력 gym workout"),
            ("figure.yoga", "요가 명상 스트레칭 yoga stretching"),
            ("moon.zzz", "수면 잠 sleep"),
            ("drop", "물 수분 water hydration"),
            ("carrot", "식단 채소 다이어트 diet vegetables"),
            ("brain", "뇌 정신 mind brain"),
            ("lungs", "호흡 폐 breathing lungs"),
            ("bandage", "상처 반창고 bandage"),
        ])),
        (.money, list([
            ("wonsign.circle", "원 돈 원화 won money"),
            ("dollarsign.circle", "달러 돈 dollar money"),
            ("eurosign.circle", "유로 euro"),
            ("yensign.circle", "엔 yen"),
            ("bitcoinsign.circle", "비트코인 코인 bitcoin crypto"),
            ("creditcard", "카드 결제 신용카드 credit card payment"),
            ("banknote", "현금 지폐 cash banknote"),
            ("chart.xyaxis.line", "투자 주식 그래프 investing stocks"),
            ("list.bullet.rectangle", "가계부 예산 내역 budget ledger"),
            ("giftcard", "상품권 기프트카드 gift card"),
            ("shippingbox", "택배 상자 주문 package order"),
            ("dollarsign.arrow.circlepath", "환전 환불 이체 exchange refund"),
        ])),
        (.symbols, list([
            ("bookmark", "북마크 책갈피 bookmark"),
            ("tag", "태그 라벨 tag label"),
            ("pin", "고정 핀 pin"),
            ("bolt", "번개 빠른 에너지 bolt fast energy"),
            ("flame", "불 핫 인기 fire hot"),
            ("exclamationmark.triangle", "중요 경고 주의 important warning"),
            ("questionmark.circle", "질문 물음표 question"),
            ("checkmark.seal", "완료 인증 확인 done verified"),
            ("lock", "잠금 비밀 개인 lock private"),
            ("bell", "알림 종 bell notification"),
            ("moon", "달 밤 moon night"),
            ("cloud", "구름 날씨 cloud weather"),
            ("crown", "왕관 최고 crown best"),
            ("trophy", "트로피 상 수상 trophy award"),
            ("infinity", "무한 infinity"),
            ("number", "숫자 번호 number"),
            ("face.smiling", "웃음 기분 smile mood"),
            ("hand.thumbsup", "좋아요 엄지 like thumbs up"),
            ("person.crop.circle", "개인 나 프로필 personal me profile"),
            ("bubble.left.and.bubble.right", "대화 채팅 메시지 chat conversation"),
        ])),
    ]

    /// Every entry, in category order.
    public static var all: [Entry] { entries.flatMap(\.items) }

    /// Entries matching `query`, by category, leaving out empty categories.
    public static func search(_ query: String) -> [(category: Category, items: [Entry])] {
        entries.compactMap { group in
            let items = group.items.filter { $0.matches(query) }
            return items.isEmpty ? nil : (group.category, items)
        }
    }

    private static func list(_ items: [(String, String)]) -> [Entry] {
        items.map { Entry(symbol: $0.0, keywords: $0.1) }
    }
}
