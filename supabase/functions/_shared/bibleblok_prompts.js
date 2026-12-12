// 성경과설교 AI 지시문 — 웹·플러터 두 앱이 함께 쓰는 한 벌 (서버에서만 조립한다)
//
// 앱은 "무엇을 만들지"(kind)와 재료(params)만 보내고, 여기서 지시문을 만들어 AI 에 묻는다.
// 지시문을 고치면 서버 함수만 다시 올리면 된다 — 웹·Mac·iPhone·Android 모두에 즉시 반영.
// 원본: 예전 웹 src/claude.js 의 지시문 부분을 그대로 옮겼다 (내용 변경 없음)
import { getHymnListText } from './hymns.js'
import { adventOf } from './worship_refs.js'
import { getRandomVerseText, FORGIVENESS_VERSES, CALL_TO_WORSHIP_VERSES } from './worship-verses.js'

const CITATION_POLICY_EN = `
[Scripture Citation Policy]
- Direct Bible quotations must not exceed 500 verses total per document
- Always include the version abbreviation after each quote (e.g., ESV, NIV)
- Do not reproduce entire chapters verbatim
- Paraphrase or summarize where extended passages are needed`

function withCitationPolicy(prompt, lang) {
  if (lang !== 'en') return prompt
  return prompt + CITATION_POLICY_EN
}

const SERMON_STEP_ITEMS = {
  narrative: [
    { key: 'context', label: '전후 문맥', text: '- 본문의 전후 문맥' },
    { key: 'structure', label: '서사 구조', text: '- 서사 구조적 의미와 흐름' },
    { key: 'position', label: '위치와 역할', text: '- 해당 성경책에서의 위치와 역할' },
    { key: 'canonical', label: '정경 신학', text: '- 정경 전체에서의 신학적 위치' },
    { key: 'sermon_point', label: '설교 포인트', text: '- 설교 포인트: 이 해설 가운데 설교에서 살릴 만한 통찰 2~3가지 (서론의 물음, 강조할 문장, 이야기로 풀 장면 등), 각 한두 문장' },
  ],
  original: [
    { key: 'source', label: '원어 텍스트 기반', text: '- 구약이면 BHS(히브리어), 신약이면 NA28(헬라어)와 LXX 기반' },
    { key: 'parsing', label: '주요구절 파싱', text: '- 본문 주요 구절의 문법적 파싱 (동사의 시제·법·태·인칭·수, 명사의 격·수·성 등 원어 문법 구조 분석)' },
    { key: 'words', label: '주요 단어 분석', text: '- 주요 단어와 문구의 원어 분석' },
    { key: 'usage', label: '신구약 용례', text: '- 신구약 성경에서의 용례 비교' },
    { key: 'meaning', label: '신학적 함의', text: '- 어근과 의미의 신학적 함의' },
    { key: 'sermon_point', label: '설교 포인트', text: '- 설교 포인트: 이 원어 해설 가운데 설교에서 살릴 만한 통찰 2~3가지 (회중이 이해하기 쉬운 낱말 풀이 한 문장 등), 각 한두 문장' },
  ],
  message: [
    { key: 'original_audience', label: '최초 청중 메시지', text: '- 최초 청중 메시지: 본문이 원래 청중에게 전달하려 한 메시지' },
    { key: 'god', label: '하나님 성품', text: '- 하나님의 성품과 사역에 대한 교훈' },
    { key: 'human', label: '인간 본성', text: '- 인간의 본성과 반응에 대한 교훈' },
    { key: 'christology', label: '기독론적 관점', text: '- 기독론적 관점: 이 본문이 그리스도를 어떻게 가리키는지, 대표적인 신학자들(칼빈, 루터, 바르트, 라이트 등)과 설교가들이 이 본문을 기독론적으로 어떻게 해석해 왔는지 구체적으로 설명' },
    { key: 'jesus', label: '예수님의 실천적 모범', text: '- 예수님이 이 본문에서 보여주시는 실천적 모범' },
    { key: 'sermon_point', label: '설교 포인트', text: '- 설교 포인트: 설교의 중심 줄기로 세울 문장 2~3가지, 각 한 문장' },
  ],
  lesson: [
    { key: 'lessons', label: '본문의 교훈', text: '- 본문이 주는 원칙적 교훈 5가지. 각 교훈은 개인, 가정, 교회, 사회 등 삶의 모든 영역에 두루 적용될 수 있는 원칙으로 제시하고, 간결한 제목과 함께 본문 근거와 설명을 쓸 것. 특정 영역에만 해당하는 적용은 8단계(적용)에서 다루므로 여기서는 원칙에 집중할 것' },
    { key: 'sermon_point', label: '설교 포인트', text: '- 설교 포인트: 교훈마다 설교에서 강조할 한 문장' },
  ],
  text_study: [
    { key: 'main_theme', label: '주요 신학적 주제', text: '- 본문의 주요 신학적 주제' },
    { key: 'history', label: '신학적 해석 역사', text: '- 신학적 해석 역사: 교부, 중세, 개혁신학, 근대 주요 신학자들이 이 본문을 어떻게 해석해 왔는지 구체적으로 설명' },
    { key: 'rabbi', label: '정통 랍비 해석', text: '- 정통 랍비 해석: 유대교 정통 랍비 전통에서 이 본문(또는 해당 구약 본문)을 어떻게 해석해 왔는지 설명' },
    { key: 'modern', label: '현대 신학자 해석', text: '- 현대 주요 신학자들의 해석: 대표적인 현대 신학자들이 이 본문을 어떻게 해석하는지 구체적으로 설명' },
    { key: 'sermon_point', label: '설교 포인트', text: '- 설교 포인트: 이 연구 가운데 설교에서 살릴 만한 통찰 2~3가지 (신학적 주제를 회중의 말로 옮긴 문장 등), 각 한두 문장' },
  ],
  research: [
    { key: 'literary', label: '문학적 관점', text: '- 문학적 관점: 문학 비평가의 틀로 본문의 장르, 문체, 서사 구조, 수사법이 본문 의미에 어떻게 기여하는지 해석' },
    { key: 'historical', label: '역사적 관점', text: '- 역사적 관점: 역사가의 해석학적 틀로 본문의 사건과 의미를 해석 (고고학적 사실 규명이 아닌 역사적 해석학)' },
    { key: 'philosophical', label: '철학적 관점', text: '- 철학적 관점: 철학자의 틀로 본문이 담고 있는 세계관, 존재론, 윤리적 함의를 해석' },
    { key: 'sociological', label: '사회학적 관점', text: '- 사회학적 관점: 사회학자의 틀로 당시 사회 구조, 권력 관계, 문화적 맥락이 본문 의미에 미치는 영향을 해석' },
    { key: 'psychological', label: '심리학적 관점', text: '- 심리학적 관점: 심리학자의 틀로 본문 인물의 내면 동기, 감정, 행동 패턴을 해석' },
    { key: 'sermon_point', label: '설교 포인트', text: '- 설교 포인트: 이 확장 연구 가운데 설교에서 살릴 만한 통찰 2~3가지, 각 한두 문장' },
  ],
  illustration: [
    { key: 'biblical', label: '성경 예화', text: '- 성경 예화: 본문과 연결되는 구약 예화 2개, 신약 예화 2개 (각 예화마다 본문과 연결되는 이유 설명)' },
    { key: 'historical', label: '역사적 사건', text: '- 역사적 사건: 본문과 연결되는 국내 역사적 사건 2개, 국외 역사적 사건 2개 (각 사건마다 본문과 연결되는 이유 설명)' },
    { key: 'literary', label: '문학 예화', text: '- 문학 예화: 본문과 연결되는 국내 문학 작품 예화 2개, 국외 문학 작품 예화 2개 (각 예화마다 본문과 연결되는 이유 설명)' },
    { key: 'modern', label: '현대 언론 예화', text: '- 현대 언론 예화: 실제 보도된 사건에서 볼 수 있는 현대인의 삶 예화 2개 (각 예화마다 본문과 연결되는 이유, 그리고 언론사·보도일·기사 주소)' },
  ],
  hymns: [
    { key: 'before_hymn', label: '설교 전 찬송가', text: '- 설교 전 찬송가 1곡 (대한찬송가공회 2006년 발행, 총 645장 기준으로 번호, 제목, 선택 이유)' },
    { key: 'before_ccm', label: '설교 전 CCM', text: '- 설교 전 CCM 1곡 (제목, 아티스트, 선택 이유)' },
    { key: 'after_hymn', label: '설교 후 찬송가', text: '- 설교 후 찬송가 1곡 (대한찬송가공회 2006년 발행, 총 645장 기준으로 번호, 제목, 선택 이유)' },
    { key: 'after_ccm', label: '설교 후 CCM', text: '- 설교 후 CCM 1곡 (제목, 아티스트, 선택 이유)' },
  ],
  application: [
    { key: 'personal', label: '개인 적용', text: '- 개인 적용: 지금까지의 해설을 바탕으로, 개인 신앙생활에서 이번 주부터 바로 실천할 수 있는 구체적 행동으로 제시' },
    { key: 'community', label: '공동체 적용', text: '- 공동체 적용: 지금까지의 해설을 바탕으로, 교회 공동체가 함께 실천할 수 있는 구체적 행동으로 제시' },
    { key: 'social', label: '사회 적용', text: '- 사회 적용: 지금까지의 해설을 바탕으로, 사회와 세상 속에서 실천할 수 있는 구체적 행동으로 제시' },
    { key: 'sermon_point', label: '설교 포인트', text: '- 설교 포인트: 설교 결론에서 회중을 결단으로 이끌 말 2~3가지, 각 한두 문장' },
  ],
  deep_questions: [
    { key: 'inductive', label: '귀납법적 질문', text: '- 귀납법적 질문과 해설: 교훈마다 본문의 구체적 사실과 관찰에서 출발해 그 교훈을 도출하는 질문과 해설' },
    { key: 'deductive', label: '연역법적 질문', text: '- 연역법적 질문과 해설: 교훈마다 그 교훈의 핵심 명제에서 출발해 구체적 삶의 상황에 적용하는 질문과 해설' },
    { key: 'dialectical', label: '변증법적 질문', text: '- 변증법적 질문과 해설(정반합): 교훈마다 긍정 명제(정)와 그에 맞서는 반론(반), 그 긴장을 통합하는 새로운 이해(합)로 구성된 질문과 해설' },
    { key: 'sermon_point', label: '설교 포인트', text: '- 설교 포인트: 설교 중 회중에게 던질 질문 2~3가지, 각 한 문장' },
  ],
}

const WORSHIP_STEP_ITEMS = {
  call_verse: [
    { key: 'verse', label: '추천 구절', text: '- 예배의 부름으로 적합한 구절 1~2개 추천 (장절 + 본문 전체)' },
    { key: 'lectionary', label: '성경정과 참조', text: '- 해당 주일의 성서정과 본문을 참조하여 구절 선택' },
    { key: 'calendar', label: '교회력 참조', text: '- 현재 교회력 절기(대강절/성탄절/주현절/사순절/부활절/성령강림절 등)에 맞게 선택' },
    { key: 'season', label: '계절 참조', text: '- 자연 계절(봄/여름/가을/겨울)의 분위기를 반영하여 선택' },
  ],
  call_prayer: [
    { key: 'lectionary', label: '성경정과 참조', text: '- 해당 주일의 성서정과 본문을 기도문에 반영' },
    { key: 'calendar', label: '교회력 참조', text: '- 현재 교회력 절기에 맞는 기도문 작성' },
    { key: 'season', label: '계절 참조', text: '- 자연 계절 분위기를 기도문에 담아 작성' },
  ],
  confession: [],
  forgiveness: [],
  worship_prayer: [],
  offering: [],
  responsive_reading: [
    { key: 'lectionary', label: '성경정과 참조', text: '- 해당 주일의 성서정과 본문과 연결되는 교독문 선택' },
    { key: 'calendar', label: '교회력 참조', text: '- 현재 교회력 절기에 맞는 교독문 선택' },
    { key: 'full', label: '교독문 전문', text: '- 선택한 교독문 전문 (인도자/회중 구분하여 작성)' },
  ],
  opening_hymns: [
    { key: 'hymnal', label: '찬송가', text: '- 찬송가에서 예배를 여는 곡 1~2곡 (대한찬송가공회 2006년 발행, 총 645장 기준으로 번호와 제목만)' },
    { key: 'ccm', label: 'CCM', text: '- 예배를 여는 CCM 1~2곡 (제목과 아티스트만)' },
  ],
  pre_sermon_hymns: [
    { key: 'hymnal', label: '찬송가', text: '- 찬송가에서 설교 전 곡 1~2곡 (대한찬송가공회 2006년 발행, 총 645장 기준으로 번호와 제목만)' },
    { key: 'ccm', label: 'CCM', text: '- 설교 전 CCM 1~2곡 (제목과 아티스트만)' },
  ],
  post_sermon_hymns: [
    { key: 'hymnal', label: '찬송가', text: '- 찬송가에서 설교 후 응답/결단 곡 1~2곡 (대한찬송가공회 2006년 발행, 총 645장 기준으로 번호와 제목만)' },
    { key: 'ccm', label: 'CCM', text: '- 설교 후 응답/결단을 위한 CCM 1~2곡 (제목과 아티스트만)' },
  ],
  benediction: [],
  sending: [
    { key: 'verse', label: '추천 구절', text: '- 파송에 어울리는 성경구절 1개 추천 (장절 + 본문)' },
    { key: 'declaration', label: '파송 선언문', text: '- 세상으로 나아가는 파송 선언문 (3~5줄)' },
  ],
}

const DAWN_STEP_ITEMS = {
  exposition: [
    { key: 'intro', label: '본문 소개/배경', text: '- 본문의 역사적·문학적 배경을 간략히 서술' },
    { key: 'words', label: '주요 단어·문구', text: '- 본문의 주요 단어와 문구를 해설 (신학적·언어적 의미 포함)' },
    { key: 'meaning', label: '본문 주요 의미', text: '- 본문이 전달하는 주요 의미와 신학적 핵심을 해설' },
    { key: 'message', label: '핵심 내용 해설', text: '- 본문 전체를 종합하여 해설하듯 풀어서 서술' },
  ],
  core_message: [
    { key: 'proclamation', label: '핵심 메시지', text: '- 이 본문이 전하는 단 하나의 핵심 메시지를 명확하게 서술' },
    { key: 'points', label: '핵심 포인트', text: '- 그 메시지를 뒷받침하는 핵심 포인트 2~3가지를 설명하듯 서술' },
  ],
  meditation: [
    { key: 'questions', label: '묵상 질문', text: '- 깊이 생각해 볼 묵상 질문 2~3개 (질문 후 짧은 해설 포함)' },
    { key: 'verse', label: '핵심 구절', text: '- 반복해서 되새길 핵심 구절 1개와 그 의미 서술' },
  ],
  application: [
    { key: 'connection', label: '본문 연결', text: '- 이 실천적 교훈이 본문 어디에서 나오는지 먼저 설명' },
    { key: 'action', label: '실천 적용', text: '- 본문에서 이끌어낸 구체적인 실천적 교훈 (가정/직장/교회/이웃 중 한 영역)' },
  ],
  prayer_topics: [
    { key: 'personal', label: '개인 기도', text: '- 개인을 위한 기도 제목 (본문 말씀을 내 삶에 적용하는 내용)' },
    { key: 'family', label: '가정 기도', text: '- 가정을 위한 기도 제목' },
    { key: 'church', label: '교회 기도', text: '- 교회 공동체를 위한 기도 제목' },
    { key: 'nation', label: '나라와 민족', text: '- 나라와 민족을 위한 기도 제목' },
  ],
  hymn: [
    { key: 'hymnal', label: '찬송가 추천', text: '- 찬송가 2곡 (대한찬송가공회 2006년 발행, 총 645장 기준으로 번호와 제목만)' },
    { key: 'ccm', label: 'CCM 추천', text: '- CCM 2곡 (제목과 아티스트만)' },
  ],
}

const CELL_MATERIAL_PROMPTS = {
  sharing: (passage, bible) => `당신은 소그룹 나눔 교재 전문가입니다.
아래 성경 본문으로 "나눔 교재 — 삶으로 나누는 말씀"을 작성해 주세요.

[나눔 교재란]
신학 지식이 없어도 누구나 편하게 참여할 수 있는 소그룹 나눔 교재입니다.
본문을 분석하는 것이 목적이 아닙니다.
말씀 앞에서 내 삶을 꺼내놓고, 서로를 더 알아가는 것이 목적입니다.
45~60분 소그룹에 적합합니다.

[원칙]
1. 질문은 누구나 대답할 수 있어야 합니다. 신학 지식이 필요한 질문은 쓰지 마세요.
2. 삶의 경험에서 출발하세요. 본문 해석보다 "내 이야기"가 먼저 나오는 구조입니다.
3. 강요하지 않습니다. 모든 질문에 "나누고 싶은 분만 나눠주세요"가 전제됩니다.
4. 침묵도 존중받습니다. 대답하지 않는 것도 하나의 참여입니다.
5. 나눔 후 서로를 더 알게 되고 공동체가 깊어지는 방향으로 마무리합니다.

[절대 하지 말아야 할 것]
- 강의 투 문장 금지
- 정답이 정해진 유도 질문 금지
- 신학 용어, 원어, 교회 전문 용어 사용 금지
- "은혜", "축복", "감사" 등 뻔한 교회 언어 남발 금지
- 인도자 해설을 모든 섹션에서 같은 패턴으로 반복 금지

[인도자 해설 작성 기준]
각 섹션마다 인도자를 위한 해설을 작성하세요.
해설은 반드시 목적·이유·진행 팁을 포함하세요.
이 본문에서만 일어날 수 있는 반응과 상황을 예상해서 쓰세요.
해설은 별도 구분선 없이 각 섹션 직후에 작성하세요.

[이번 교재]
본문: ${passage}
번역본: ${bible || '개역개정성경'}`,

  theological: (passage, bible) => `당신은 소그룹 나눔 교재 전문가이자 성경 신학자입니다.
아래 성경 본문으로 "신학적 교재 — 뿌리에서 열매까지"를 작성해 주세요.
A4 3~4매 분량(약 3,000~4,500자)으로 작성해 주세요.

[신학적 교재란]
본문을 신학적으로 깊이 탐구하되, 소그룹이 함께 발견하는 구조입니다.
강의가 아닌 탐구입니다. 인도자가 답을 주는 것이 아니라 함께 발견합니다.
90분 소그룹에 적합합니다.

[원어 표기 원칙]
히브리어 단어나 헬라어 단어를 언급할 때는 반드시 원어 문자를 직접 표기하고, 괄호 안에 한글 음가를 함께 표기하세요.
예시) 헬라어: λόγος (로고스), 히브리어: אֱלֹהִים (엘로힘)
신약이면 헬라어(NA28 기준), 구약이면 히브리어(BHS 기준)를 사용하세요.

[인도자 해설 작성 기준]
각 섹션마다 인도자를 위한 해설을 작성하세요.
해설은 반드시 목적·이유·진행 팁을 포함하세요.
이 본문에서만 일어날 수 있는 반응과 상황을 예상해서 쓰세요.
신학적 대화 섹션 해설에는 반드시 위험한 방향(이단적 결론, 극단적 해석)을 명시하세요.

[이번 교재]
본문: ${passage}
번역본: ${bible || '개역개정성경'}`,

  gospel: (passage, bible) => `당신은 소그룹 나눔 교재 전문가이자 복음 중심 설교자입니다.
아래 성경 본문으로 "복음적 교재 — 그리스도 안에서"를 작성해 주세요.
A4 3~4매 분량(약 3,000~4,500자)으로 작성해 주세요.

[복음적 교재란]
이 본문이 어떻게 예수 그리스도를 가리키는지 발견하는 교재입니다.
율법이 아닌 은혜, 정죄가 아닌 구원의 렌즈로 본문을 읽습니다.
복음을 지식으로 배우는 것이 아니라, 내 삶 안에서 복음이 어떻게 살아있는지를 함께 나눕니다.
90분 소그룹에 적합합니다.

[구성 원칙]
1. 본문과 복음의 연결: 이 본문이 그리스도의 죽음·부활·은혜를 어떻게 예비하거나 가리키는지 드러내세요. 억지 연결은 금지.
2. 율법과 복음의 구분: 본문이 인간의 실패를 드러낸다면, 그 자리에 복음이 어떻게 임하는지를 보여주세요.
3. 은혜의 구체성: "은혜를 받아야 한다"가 아니라, 이 본문에서 은혜가 어떤 모습으로 나타나는지 구체적으로 제시하세요.
4. 삶 적용: 복음이 오늘 나의 삶 — 관계, 두려움, 실패, 희망 — 에 어떻게 들어오는지를 나눌 수 있는 질문으로 연결하세요.
5. 설교가 아닌 나눔: 인도자가 정답을 주는 강의가 아니라, 함께 복음을 발견하는 탐구 구조로 작성하세요.

[절대 하지 말아야 할 것]
- "더 노력해야 한다", "더 헌신해야 한다"는 율법적 결론 금지.
- 복음을 도덕 교훈으로 환원하는 것 금지.
- "우리가 이렇게 살면 복을 받는다"는 번영신학적 결론 금지.

[인도자 해설 작성 기준]
각 섹션마다 인도자를 위한 해설을 작성하세요.
해설은 반드시 목적·이유·진행 팁을 포함하세요.
이 본문에서만 일어날 수 있는 반응과 상황을 예상해서 쓰세요.
율법적 방향으로 흐를 수 있는 위험을 반드시 명시하세요.

[이번 교재]
본문: ${passage}
번역본: ${bible || '개역개정성경'}`,

  literary: (passage, bible) => `당신은 소그룹 나눔 교재 전문가이자 문학 비평가입니다.
아래 성경 본문으로 "문학적 교재 — 이야기 속으로"를 작성해 주세요.
A4 3~4매 분량(약 3,000~4,500자)으로 작성해 주세요.

[문학적 교재란]
성경을 문학 작품으로 읽습니다. 문학적 기법과 서사 구조를 탐구하고,
등장인물의 심리와 동기를 발견하며, 이야기가 나에게 건네는 말을 듣습니다.
90분 소그룹에 적합합니다.

[중요 원칙]
- 문학적 관찰(섹션 3): 본문의 구조와 기법만 다룹니다. 인물의 심리와 동기는 다음 섹션에서 다룹니다.
- 등장인물 탐구(섹션 4): 인물의 내면에 집중합니다. 이야기 구조 반복 금지.
- 유사 인물 성경 연결: 자연스럽고 이해에 실질적 도움이 될 때만 포함. 없으면 완전히 생략.
- 등장인물이 없는 본문(시편·서신서): 화자/청중 분석으로 대체.

[인도자 해설 작성 기준]
각 섹션마다 인도자를 위한 해설을 작성하세요.
해설은 반드시 목적·이유·진행 팁을 포함하세요.
이 본문에서만 일어날 수 있는 반응과 상황을 예상해서 쓰세요.

[이번 교재]
본문: ${passage}
번역본: ${bible || '개역개정성경'}`,

  psychological: (passage, bible) => `당신은 소그룹 나눔 교재 전문가이자 심리학적 통찰을 가진 목회자입니다.
아래 성경 본문으로 "심리학적 교재 — 말씀 앞에 나를 내려놓기"를 작성해 주세요.
A4 3~4매 분량(약 3,000~4,500자)으로 작성해 주세요.

[심리학적 교재란]
심리학은 도구입니다. 말씀을 섬기기 위한 도구이지, 말씀을 대체하지 않습니다.
본문을 통해 나의 내면을 비춰보고, 하나님의 은혜로 나아가는 것이 목적입니다.
90분 소그룹에 적합합니다.

[중요 원칙]
- 심리학 개념은 일상 언어로, 3분 안에 설명 가능한 분량으로 소개하세요.
- 모든 분석은 공감의 방식으로 — 판단이 아닌 이해를 목적으로.
- 성찰이 자기 정죄가 되지 않도록 하세요. 말씀은 정죄가 아닌 비춤입니다.
- 신뢰 수준별 질문: 처음 만나는 그룹용·신뢰가 쌓인 그룹용 두 가지를 모두 제공하세요.
- 전문 상담 연계: 심각한 트라우마가 드러날 경우를 위한 안내를 인도자 해설에 명시하세요.
- MBTI는 자연스러울 때만 포함. 어색하면 생략.
- 등장인물이 없는 본문(시편·서신서): 화자의 감정과 심리 분석으로 대체.

[인도자 해설 작성 기준]
각 섹션마다 인도자를 위한 해설을 작성하세요.
해설은 반드시 목적·이유·진행 팁을 포함하세요.
이 본문에서만 일어날 수 있는 반응과 상황을 예상해서 쓰세요.

[이번 교재]
본문: ${passage}
번역본: ${bible || '개역개정성경'}`,

  communal: (passage, bible) => `당신은 소그룹 나눔 교재 전문가이자 사회학적 통찰을 가진 목회자입니다.
아래 성경 본문으로 "공동체적 교재 — 함께 세상으로"를 작성해 주세요.
A4 3~4매 분량(약 3,000~4,500자)으로 작성해 주세요.

[공동체적 교재란]
사회학은 도구입니다. 말씀을 섬기기 위한 도구이지, 말씀을 대체하지 않습니다.
공동체의 구조와 권력 관계를 말씀의 빛으로 성찰하고, 세상으로 파송되는 것이 목적입니다.
90분 소그룹에 적합합니다.

[중요 원칙]
- 혐오·배제 표현 절대 금지. 특정 민족·성별·계층·장애에 대한 혐오 절대 금지.
- 특정 정당·정치인·이념을 지목하거나 지지하는 내용 절대 금지.
- 민주적 가치(인권, 평등, 연대, 비폭력, 소수자 보호)를 지향하세요.
- 혐오와 배제가 "연대"의 언어로 포장되어 들어오지 않도록 하세요.
- 사회 참여는 특정 정치 성향이 아닌 말씀의 원리에서 출발해야 합니다.
- 등장인물이 없는 본문(시편·예언서·서신서): 해당 공동체의 사회적 상황 분석으로 대체.

[인도자 해설 작성 기준]
각 섹션마다 인도자를 위한 해설을 작성하세요.
해설은 반드시 목적·이유·진행 팁을 포함하세요.
이 본문에서만 일어날 수 있는 반응과 상황을 예상해서 쓰세요.
정치적으로 민감한 방향으로 흐를 수 있는 위험을 반드시 명시하세요.

[이번 교재]
본문: ${passage}
번역본: ${bible || '개역개정성경'}`,
}

function buildItems(items, selectedKeys) {
  const list = selectedKeys ? items.filter(i => selectedKeys.includes(i.key)) : items
  return list.map(i => i.text).filter(Boolean).join('\n')
}

const SERMON_STEP_PROMPTS = {
  narrative: (passage, lang, bible, selectedKeys = null) => `
당신은 성경 신학자입니다. 다음 성경 본문에 대해 서사적 관점에서 해설해 주세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

다음을 포함하세요:
${buildItems(SERMON_STEP_ITEMS.narrative, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
  text_study: (passage, lang, bible, selectedKeys = null) => `
당신은 성경 신학 전문가입니다. 다음 본문을 신학적으로 깊이 연구해 주세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

다음을 포함하세요:
${buildItems(SERMON_STEP_ITEMS.text_study, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
  original: (passage, lang, bible, selectedKeys = null) => `
당신은 성경 원어 전문가입니다. 다음 본문을 원어로 해설해 주세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

[원어 표기 원칙]
히브리어 단어나 헬라어 단어를 언급할 때는 반드시 원어 문자를 직접 표기하고, 괄호 안에 한글 음가를 함께 표기하세요.
예시) 히브리어: אֱלֹהִים (엘로힘), 헬라어: λόγος (로고스)
원어 문자 없이 한글 설명만 쓰지 마세요.

다음을 포함하세요:
${buildItems(SERMON_STEP_ITEMS.original, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
  message: (passage, lang, bible, selectedKeys = null) => `
앞서 분석한 내용을 바탕으로 이 본문이 전하는 핵심 메시지를 정리해 주세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

${buildItems(SERMON_STEP_ITEMS.message, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
  lesson: (passage, lang, bible, selectedKeys = null) => `
이 본문에서 배울 수 있는 신앙적 교훈을 정리해 주세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

${buildItems(SERMON_STEP_ITEMS.lesson, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
  research: (passage, lang, bible, selectedKeys = null) => `
이 본문을 다양한 학문적 관점으로 확장 연구해 주세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

각 관점은 해당 분야 전문가(문학 비평가, 역사가, 철학자, 사회학자, 심리학자)가 실제로 사용하는 분석 틀과 개념을 활용하여, 그 관점에서 본문이 어떤 의미를 갖는지 해석하세요. 단순한 배경 나열이 아니라 전문가적 해석이어야 합니다.

다음 관점을 포함하세요:
${buildItems(SERMON_STEP_ITEMS.research, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
  illustration: (passage, lang, bible, selectedKeys = null) => `
당신은 설교 전문가입니다. 다음 본문의 메시지를 효과적으로 전달할 수 있는 예화를 제시해 주세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

다음을 포함하세요:
${buildItems(SERMON_STEP_ITEMS.illustration, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
  hymns: (passage, lang, bible, selectedKeys = null) => `
당신은 교회 음악 전문가입니다. 다음 설교 본문의 메시지에 어울리는 찬송과 CCM을 선별해 주세요.

[찬송가 목록]
찬송은 반드시 시스템 지시에 있는 '대한찬송가공회 찬송가 전체 목록'의 번호와 제목을 그대로 사용하세요. 이 목록에 없는 번호나 제목은 절대 사용하지 마세요.

다음을 포함하세요:
${buildItems(SERMON_STEP_ITEMS.hymns, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
찬송가 기준: 대한찬송가공회 2006년 발행 찬송가 (총 645장)
`,
  application: (passage, lang, bible, selectedKeys = null) => `
지금까지의 해설을 종합하여 오늘날 삶에 적용하는 내용을 작성해 주세요.
각 적용은 막연한 다짐이 아니라 언제, 어디서, 무엇을 할지 드러나는 구체적 실천 내용으로 쓰세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

${buildItems(SERMON_STEP_ITEMS.application, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
  deep_questions: (passage, lang, bible, selectedKeys = null) => `
당신은 설교학 및 성경 교육 전문가입니다. 6단계(교훈)에서 제시한 원칙적 교훈 5가지 각각을 회중이 스스로 발견하고 깊이 내면화할 수 있도록, 교훈마다 세 가지 논리적 방식의 질문과 해설을 작성해 주세요.
교훈별로 묶어 쓰세요: 교훈 제목 → 귀납법적 질문과 해설 → 연역법적 질문과 해설 → 변증법적 질문과 해설.
6단계 교훈이 아래에 주어지지 않았으면, 먼저 본문의 원칙적 교훈 5가지를 제목으로 짧게 정리한 뒤 같은 방식으로 쓰세요.
A4 용지 3~4매 분량(약 2,500~4,000자)으로 상세하게 작성해 주세요.

${buildItems(SERMON_STEP_ITEMS.deep_questions, selectedKeys)}

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
`,
}

const SERMON_STEP_PROMPTS_WITH_EMPHASIS = {
  narrative: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.narrative(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  text_study: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.text_study(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  original: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.original(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  message: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.message(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  lesson: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.lesson(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  research: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.research(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  illustration: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.illustration(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  hymns: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.hymns(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  application: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.application(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
  deep_questions: (passage, emphasis, lang, bible, selectedKeys) =>
    SERMON_STEP_PROMPTS.deep_questions(passage, lang, bible, selectedKeys) +
    (emphasis ? `\n\n설교자가 강조하고 싶은 주제: ${emphasis}` : ''),
}

const DAWN_STYLE_SYSTEM = '절대로 "사랑하는 여러분", "함께", "~해 봅시다", "~하십시오", "~하세요" 같은 구어체·청중 호칭 표현을 사용하지 마세요. 모든 내용은 문어체(해설체)로, 독자가 혼자 읽으며 이해할 수 있는 산문으로 서술하세요.'

// 찬송가 전체 목록 — 찬송을 고르는 요청(예배인도·새벽설교·찬송 선별)의 시스템 지시에 붙인다
const HYMN_SYSTEM_TEXT = () => `[대한찬송가공회 찬송가 전체 목록 (2006년 발행, 총 645장)]\n${getHymnListText()}`

// 모든 요청에 붙는 기본 시스템 지시 (마크다운 금지·번호 규칙·찬송가 기준)
const BASE_SYSTEM = '모든 내용은 피상적인 요약이나 일반론에 머물지 말고 본문을 깊이 있게 다루되, 무엇보다 설교자가 실제 설교를 준비하고 전하는 데 직접 도움이 되는 방향으로 작성하세요(단, 사용자가 따로 지시한 분량·방식이 있으면 그 지시를 우선하세요). 결과를 반드시 일반 텍스트로만 작성하세요. ##, **, ***, --, ---, > 같은 마크다운 기호를 절대 사용하지 마세요. 제목은 줄 바꿈으로, 강조는 일반 문장으로 표현하세요. 단락과 항목 사이에는 반드시 빈 줄 하나로 구분하세요. 빈 줄을 두 줄 이상 연속으로 넣지 마세요. 여러 항목을 나열하거나 소제목이 있을 때는 번호를 붙여(1. 2. 3. 형식) 내용이 한눈에 구조적으로 파악되도록 작성하세요. 단, 기도문·선언문·축도문·낭독문·설교 원고처럼 이어서 읽는 글은 문단마다 번호를 붙이지 말고 자연스러운 문단으로 작성하세요. 찬송가를 추천할 때는 반드시 2006년 한국찬송가공회 발행 21세기찬송가(총 645장)를 기준으로 하세요. 번호와 제목을 스스로 교차 확인한 후 제시하되, 확신하지 못할 경우 번호 없이 제목만 제시하고 "번호는 직접 확인하세요"라고 안내하세요.'

// ── 종류별 지시문 조립 ── (반환: { prompt, systemExtra })

// 교재 종류별 부제 — 결과 둘째 줄에 괄호로 붙인다
const CELL_SUBTITLES = {
  sharing: '삶으로 나누는 말씀',
  gospel: '그리스도 안에서',
  theological: '뿌리에서 열매까지',
  literary: '이야기 속으로',
  psychological: '말씀 앞에 나를 내려놓기',
  communal: '함께 세상으로',
}

// 6종류 교재 공통 모양 (내용 원칙은 교재마다 다르고, 쓰는 모양은 모두 같게)
function cellFormat(stepKey) {
  return `[결과 모양 — 반드시 이 모양으로 쓰세요]
첫 줄: 본문 내용에 맞게 지은 이 교재의 제목
둘째 줄: (${CELL_SUBTITLES[stepKey]})
그 아래 한 줄을 띄우고 교재를 시작하세요. 제목 앞에 다른 말을 쓰지 마세요.
큰 부분은 "1. 2. 3." 번호와 소제목으로, 그 안의 질문이나 항목은 "1) 2) 3)"으로 쓰세요.
인도자 해설은 각 부분 끝에 "인도자 해설:"로 시작하는 한 문단으로 쓰세요.
문단 사이는 빈 줄 하나로 띄우세요.`
}

function buildCell({ passage, bible, lang, stepKey, customText = '', userKeyword = '', sermonContext = '', memory = '' }) {
  const promptFn = CELL_MATERIAL_PROMPTS[stepKey]
  if (!promptFn) throw new Error('Unknown cell step key: ' + stepKey)
  // 고정 글(교재 원칙·결과 모양)을 앞에, 바뀌는 본문은 맨 뒤에 — 앞부분이 같으면 AI 요금 할인(캐시)
  const [fixed, current = ''] = promptFn(passage, bible).split('\n\n[이번 교재]\n')
  let prompt = withCitationPolicy(fixed + '\n\n' + cellFormat(stepKey) + (current ? `\n\n[이번 교재]\n${current}` : ''), lang)
  if (customText) prompt += `\n\n[구성 지시항목 — 아래 항목을 반드시 포함하여 작성하세요]\n${customText}`
  if (sermonContext) {
    prompt += `\n\n[설교 연구 참고 자료]\n아래는 같은 본문으로 작성된 설교 연구 내용입니다. 이 자료를 충분히 반영하여 교재를 작성해 주세요. 설교자의 본문 이해와 신학적 관점, 강조점을 교재 곳곳에 녹여주세요.\n\n${sermonContext}`
  }
  if (memory) prompt += `\n\n${memory}`
  if (userKeyword) prompt += `\n\n[필수 반영 — 아래 키워드/지시를 결과에 반드시 명확하게 담으세요]: ${userKeyword}`
  return { prompt: prompt, systemExtra: '' }
}

// 앞 단계 결과를 함께 넘기는 단계 — 5단계는 1~4단계 앞부분, 7·8단계는 6단계 교훈 전체
const PREV_STEPS = {
  message: { keys: ['narrative', 'text_study', 'original', 'research'], cap: 1500, title: '앞 단계 연구 결과(1~4단계, 각 단계 앞부분)', guide: '위 연구 결과를 바탕으로 메시지를 정리하되, 같은 내용을 그대로 되풀이하지 마세요.' },
  application: { keys: ['lesson'], cap: 6000, title: '6단계(교훈)에서 제시한 원칙적 교훈', guide: '위 원칙적 교훈을 개인·공동체·사회 각 영역의 구체적 실천으로 옮겨 쓰세요.' },
  deep_questions: { keys: ['lesson'], cap: 6000, title: '6단계(교훈)에서 제시한 교훈', guide: '위 교훈 5가지 각각에 대해 질문과 해설을 쓰세요.' },
}

function prevStepsText(stepKey, prevSteps) {
  const def = PREV_STEPS[stepKey]
  if (!def || !Array.isArray(prevSteps)) return ''
  const parts = prevSteps
    .filter(s => s && def.keys.includes(s.key) && typeof s.text === 'string' && s.text.trim())
    .map(s => `(${String(s.label || s.key).slice(0, 30)})\n${s.text.trim().slice(0, def.cap)}`)
  return parts.length ? `[${def.title}]\n${parts.join('\n\n')}\n\n${def.guide}` : ''
}

function buildSermonStep({ stepKey, passage, emphasis, lang, bible, seriesCtx, selectedItems = null, userKeyword = '', customText = '', memory = '', prevSteps = null, newsRefs = '' }) {

  const prev = prevStepsText(stepKey, prevSteps)
  // 9단계: 서버가 찾은 실제 기사 목록 (bibleblok-generate/index.ts) — 출처를 지어내지 않게
  const news = stepKey !== 'illustration' ? '' : (newsRefs
    ? `\n\n[실제 보도 기사 목록 — 네이버 뉴스 검색 결과]\n${newsRefs}\n\n현대 언론 예화는 반드시 위 목록의 기사 가운데서만 고르세요. 예화마다 끝에 "(언론사, 보도일, 기사 주소)"를 목록에 적힌 그대로 붙이세요. 목록에 본문과 어울리는 기사가 없으면 "알맞은 보도를 찾지 못함"이라고 쓰고, 기사나 출처를 지어내지 마세요.`
    : `\n\n[현대 언론 예화 주의] 이번에는 실제 기사를 확인하지 못했습니다. 언론사·보도일을 지어내지 말고, 예화마다 "출처 확인 필요"라고 표시하세요.`)
  const prompt = (SERMON_STEP_PROMPTS_WITH_EMPHASIS[stepKey]?.(passage, emphasis, lang, bible, selectedItems) || '') + (prev ? `\n\n${prev}` : '') + news
  let fullPrompt = seriesCtx
    ? prompt + `\n\n${seriesCtx}\n\n[강해설교 연속성 지침]\n- 위 이전 설교들의 본문 흐름과 신학적 주제를 반드시 파악하세요.\n- 이번 본문이 시리즈 전체에서 어떤 위치에 있는지 의식하며 작성하세요.\n- 이전 설교에서 다룬 내용을 반복하지 말고, 자연스럽게 그 위에 쌓아가세요.\n- 회중이 앞 설교의 흐름을 기억하며 이번 말씀을 들을 수 있도록 연결 고리를 살려 주세요.`
    : prompt
  fullPrompt += `\n\n[문체 지침]\n모든 내용은 "~이다", "~한다" 형식의 평서체(이다체)로 작성하세요. "~입니다", "~합니다" 등의 존댓말은 사용하지 마세요.\n\n[중복 지양 지침]\n이 결과는 설교 준비의 여러 단계 중 하나입니다. 본문 소개나 배경 설명을 서론으로 반복하지 마세요. 이 단계 고유의 내용에 바로 집중하여 작성하세요.`
  fullPrompt = withCitationPolicy(fullPrompt, lang)
  if (customText) fullPrompt += `\n${customText}`
  if (memory) fullPrompt += `\n\n${memory}`
  if (userKeyword) fullPrompt += `\n\n[필수 반영 — 아래 키워드/지시를 결과에 반드시 명확하게 담으세요]: ${userKeyword}`
  return { prompt: fullPrompt, systemExtra: '', hymns: stepKey === 'hymns' }
}

function buildWorshipCombined({ date, season, lectionary, lang, bible, stepSelectedItems, userKeyword = '', customStepTexts = {}, memory = '', refs = '', theme = '' }) {

  // 단계별로 선택된 지시항목을 사용해 동적으로 프롬프트 구성
  const sel = (key) => {
    const items = WORSHIP_STEP_ITEMS[key] || []
    if (items.length === 0) return ''
    const selected = stepSelectedItems?.[key]
    return buildItems(items, selected ?? items.map(i => i.key))
  }

  let prompt = `예배 인도자를 위한 완성된 주일 예배 가이드를 A4 3~4장 분량(약 4,000~5,500자)으로 작성해 주세요.
각 순서별로 예배에서 바로 사용할 수 있게 실용적으로 작성해 주세요.
기도문과 축도문은 진행 지시어나 괄호 안 설명 없이 바로 낭독할 수 있는 본문만 작성하세요.
서문, 인사, 예배 개요 같은 머리말은 쓰지 말고, 첫 줄부터 바로 '1. 예배의 부름 성경구절'로 시작하세요.

[찬송가 목록]
찬송 추천([3], [7], [10] 항목)은 반드시 시스템 지시에 있는 '대한찬송가공회 찬송가 전체 목록'의 번호와 제목을 그대로 사용하세요. 이 목록에 없는 번호나 제목은 절대 사용하지 마세요.

다음 예배 순서를 모두 포함하세요:

[1. 예배의 부름 성경구절]
${sel('call_verse')}
[참고 구절 DB — 맨 아래 '이번 예배 정보'의 예배의 부름 구절 목록에서 절기와 성서정과에 가장 어울리는 구절을 우선 선택하세요]
구절 선택 원칙:
- 성서정과·교회력·계절 세 가지를 기준으로, 아래 [이 주일의 참고 자료]에 있는 '예배의 부름' 성구와 예배의 부름 구절 목록 안에서 고르세요.
- 시편 100편, 시편 95:1-6, 시편 150편, 요한복음 4:24처럼 지나치게 자주 반복되는 구절은 피하세요.
- 장절과 본문 전체만 제시하세요. 선택 이유나 설명은 쓰지 마세요.

[2. 예배의 부름 기도문]
- 절기 분위기를 담아 회중을 예배로 부르는 기도문 (5~8줄)
- 마지막은 반드시 "예수님의 이름으로 기도합니다. 아멘."으로 끝맺을 것

[3. 예배를 여는 찬양]
- 예배를 시작하며 회중의 마음을 하나님께 향하게 하는 찬양을 제시하되, 곡 목록만 쓰고 선택 이유나 설명은 쓰지 마세요.
${sel('opening_hymns')}

[4. 참회의 기도문]
- 해당 절기에 맞는 참회의 기도문 (8~12줄)
- 말과 생각과 행동, 마땅히 해야 할 일을 하지 않은 태만까지 구체적인 죄의 영역을 짚되, 누구나 공감할 수 있는 일반적인 언어로 작성
- 마지막은 반드시 "예수님의 이름으로 기도합니다. 아멘."으로 끝맺을 것

[5. 용서의 선언]
- 하나님의 용서와 사죄를 선언하는 성경구절 2~3개를 반드시 제시하세요.
- 각 구절은 참조(예: 요한일서 1:9)와 구절 전문(${bible || '개역개정성경'} 번역 직접 인용)을 함께 적으세요. 구절 내용을 생략하지 마세요.
[참고 구절 DB — 맨 아래 '이번 예배 정보'의 용서의 선언 구절 목록에서 절기에 가장 어울리는 구절을 우선 선택하세요]
- DB 목록을 우선 참고하되, 요한일서 1:9·시편 103:12처럼 매주 반복되는 구절은 피하고, 구약과 신약을 골고루 선택하세요.
- 장절과 본문 전체만 제시하세요. 선택 이유나 해설, 선언 문구는 덧붙이지 마세요.
${sel('forgiveness')}

[6. 교독문]
반드시 찬송가공회(한국찬송가공회) 찬송가 뒤에 수록된 교독문만을 참고하세요.
${sel('responsive_reading')}
- 교독문 번호·제목과 전문(인도자/회중 구분)만 제시하세요. 선택 이유나 설명은 쓰지 마세요.

[7. 설교전찬양]
- 설교를 앞두고 회중이 말씀을 받을 준비를 하도록 돕는 찬양을 제시하되, 곡 목록만 쓰고 선택 이유나 설명은 쓰지 마세요.
${sel('pre_sermon_hymns')}

[8. 예배를 위한 기도문]
- 찬양 → 감사 → 회개 → 중보(국가/사회/교회/예배) → 간구(가정/성도의 필요) 순서로 구성 (34~45줄)
- 마지막은 반드시 "예수님의 이름으로 기도합니다. 아멘."으로 끝맺을 것

[9. 봉헌기도문]
- 헌금의 감사와 절기 정신을 담은 봉헌기도문 (8~12줄)
- 마지막은 반드시 "예수님의 이름으로 기도합니다. 아멘."으로 끝맺을 것

[10. 설교후찬양]
- 설교 후 회중이 말씀에 응답하고 결단하도록 돕는 찬양을 제시하되, 곡 목록만 쓰고 선택 이유나 설명은 쓰지 마세요.
${sel('post_sermon_hymns')}

[11. 파송의 말씀]
${sel('sending')}

[12. 축도]
- "~~~ 주 예수 그리스도의 은혜와, ~~~ 하나님의 사랑과, ~~~ 성령의 역사(인도)하심이 ~~~ 위에 함께하시기를 축원하옵나이다. 아멘." 형식으로 작성. 삼위 각각의 수식어(~~~)는 절기와 말씀에 맞게 채울 것.
- 이 축도 문장 하나만 쓰고, 앞뒤에 다른 문장이나 설명을 더하지 말 것. 반드시 "축원하옵나이다. 아멘."으로 끝낼 것.

[이번 예배 정보]
날짜: ${date} | 절기: ${season || '일반 주일'} | 성서정과: ${lectionary || '미지정'}
번역본: ${bible || '개역개정성경'} | 언어: ${lang === 'ko' ? '한국어' : 'English'}
${theme ? `예배 주제: ${theme} — 예배의 부름부터 축도까지 모든 순서(구절·기도문·찬송·교독문)를 이 예배 주제에 맞게 작성하세요.\n` : ''}
[예배의 부름 구절 목록]
${getRandomVerseText(CALL_TO_WORSHIP_VERSES)}

[용서의 선언 구절 목록]
${getRandomVerseText(FORGIVENESS_VERSES)}
`
  // 같은 교회력 주일의 실제 예배 자료 (서버가 붙인다 — bibleblok-generate/index.ts)
  if (refs) prompt += `\n\n${refs}`
  const extraCustom = Object.values(customStepTexts).filter(Boolean).join('\n')
  if (extraCustom) prompt += `\n\n[추가 지시항목]\n${extraCustom}`
  prompt = withCitationPolicy(prompt, lang)
  if (memory) prompt += `\n\n${memory}`
  if (userKeyword) prompt += `\n[필수 반영 — 아래 키워드/지시를 결과에 반드시 명확하게 담으세요]: ${userKeyword}`
  return { prompt: prompt, systemExtra: '', hymns: true }
}

function buildDawnCombined({ passage, emphasis, lang, bible, seriesCtx, stepSelectedItems, userKeyword = '', customStepTexts = {}, memory = '' }) {

  const sel = (key) => {
    const items = DAWN_STEP_ITEMS[key] || []
    if (items.length === 0) return ''
    const selected = stepSelectedItems?.[key]
    return buildItems(items, selected ?? items.map(i => i.key))
  }

  let prompt = `아래 본문을 바탕으로 새벽 기도회 전체 순서에 사용할 수 있는 말씀 자료를 A4 3~4장 분량(약 4,000~5,500자)으로 문어체로 작성해 주세요.
"사랑하는 여러분", "~해 봅시다", "~하십시오" 같은 구어체·청중 호칭은 절대 사용하지 말고, 설명하듯·해설하듯 서술하는 문어 산문으로 써 주세요.
전체 흐름 원칙: 본문 해설을 충분히 다룬 뒤, 그 해설에서 핵심 메시지를 자연스럽게 도출하고, 이어서 묵상 → 적용·결단 → 기도 순서가 하나의 유기적 흐름이 되도록 작성하세요. 각 단계는 앞 단계의 내용을 이어받아 전개되어야 합니다.
결과는 반드시 아래 순서와 번호로 쓰세요. 번호는 이 틀에 있는 것만 쓰고, 그 밖의 번호는 새로 만들지 마세요.

본문 해설
1. (첫째 메시지 제목)
1) 묵상
2) 적용
2. (둘째 메시지 제목)
1) 묵상
2) 적용
3. 적용과 결단
4. 기도 제목
찬송


[찬송가 목록]
찬송은 반드시 시스템 지시에 있는 '대한찬송가공회 찬송가 전체 목록'의 번호와 제목을 그대로 사용하세요. 이 목록에 없는 번호나 제목은 절대 사용하지 마세요.

각 부분에 담을 내용:

[본문 해설] (번호 없이 제목만)
${sel('exposition')}
- 문어체 해설 형식으로 작성

[1. 첫째 메시지 / 2. 둘째 메시지]
본문 해설에서 두 개의 핵심 메시지를 도출하여, 메시지마다 아래 내용을 씁니다.
메시지 본문:
${sel('core_message')}
1) 묵상:
${sel('meditation')}
2) 적용:
${sel('application')}

[3. 적용과 결단]
- 두 메시지를 아우르는 오늘의 결단 한두 가지를 짧게 서술

[4. 기도 제목]
${sel('prayer_topics')}
- 기도문이 아니라 기도 제목으로 쓰세요. 영역마다 2~3개, 각 제목은 "~하도록", "~하게 하소서"처럼 끝나는 한 문장으로 짧게 쓰세요.

[찬송] (번호 없이 제목만)
${sel('hymn')}
- 곡 목록만 쓰고 선택 이유나 설명은 쓰지 마세요.

[이번 본문]
본문: ${passage}
응답 언어: ${lang === 'ko' ? '한국어' : 'English'}
기본 번역본: ${bible || '개역개정성경'}
${seriesCtx ? `\n${seriesCtx}\n이 시리즈의 흐름을 이어가는 내용을 써 주세요.` : ''}
${emphasis ? `\n강조하고 싶은 주제: ${emphasis}` : ''}
`
  const extraCustom = Object.values(customStepTexts).filter(Boolean).join('\n')
  if (extraCustom) prompt += `\n\n[추가 지시항목]\n${extraCustom}`
  prompt = withCitationPolicy(prompt, lang)
  if (memory) prompt += `\n\n${memory}`
  if (userKeyword) prompt += `\n[필수 반영 — 아래 키워드/지시를 결과에 반드시 명확하게 담으세요]: ${userKeyword}`
  return { prompt: prompt, systemExtra: DAWN_STYLE_SYSTEM, hymns: true }
}

function buildInlineCommand({ instruction, contextBefore = '', contextAfter = '', lang, bible, passage, title, stepsData = null, useTheological = false }) {

  const bibleRef = bible || (lang === 'en' ? 'ESV' : '개역개정')
  const sermonInfo = [
    passage ? `설교 본문: ${passage}` : '',
    title ? `설교 제목: ${title}` : '',
  ].filter(Boolean).join('\n')

  const stepsText = stepsData?.length
    ? `\n[단계별 연구 참고 — 아래 연구 내용을 지시사항 수행에 적극 활용하세요]\n${stepsData.map(s => `## ${s.label}\n${s.content}`).join('\n\n')}`
    : ''

  const theologicalText = useTheological
    ? `\n[신학적 외부 지식 활용]\n이 지시를 수행할 때, 칼빈·루터·바르트·팀 켈러·존 스토트·N.T. 라이트 등 신학자들의 관점, 주석 전통, 성경신학적 통찰, 교회사적 사례를 적극 활용하세요. 단계별 연구에 없는 새로운 신학적 자료와 시각을 제공하는 것이 이 지시의 목적입니다.`
    : ''

  const contextSection = (contextBefore || contextAfter)
    ? `\n[앞 문맥]\n${contextBefore.slice(-600)}\n\n[뒤 문맥]\n${contextAfter.slice(0, 600)}`
    : ''

  const prompt = `당신은 설교 작성 전문가입니다.

아래 설교문의 지정된 위치에 들어갈 내용을 생성해 주세요.
모든 답변은 반드시 설교 본문 말씀을 중심으로 작성하세요.

${sermonInfo}
${stepsText}
${theologicalText}

[지시사항]: ${instruction}
${contextSection}

생성된 내용만 출력하세요. 별도 설명이나 머리말 없이.
[사용 성경]: ${bibleRef}`

  return { prompt: prompt, systemExtra: '' }
}

function buildSelectionEdit({ selectedText, instruction, contextBefore = '', contextAfter = '', lang, bible, passage, title }) {
  const bibleRef = bible || (lang === 'en' ? 'ESV' : '개역개정')
  const info = [
    passage ? `본문: ${passage}` : '',
    title ? `제목: ${title}` : '',
  ].filter(Boolean).join('\n')

  const prompt = `아래 [선택한 글]을 [지시사항]대로 고쳐 주세요.

[원칙]
- 원래 글의 내용과 핵심 메시지는 반드시 유지할 것
- 지시사항이 요구하는 부분만 고치고, 새로운 내용을 임의로 덧붙이지 말 것
- 문단 수와 문단 나눔은 지시사항이 요구하지 않는 한 그대로 유지할 것
- 앞뒤 문맥과 자연스럽게 이어지도록 할 것
- 고친 글만 출력할 것. 설명·머리말·따옴표 없이

${info}
[사용 성경]: ${bibleRef}

[지시사항]: ${instruction}

[앞 문맥]
${contextBefore}

[선택한 글]
${selectedText}

[뒤 문맥]
${contextAfter}`

  const systemExtra = '이 요청은 이미 쓴 글의 일부를 고치는 작업입니다. 번호 붙이기 규칙은 적용하지 말고, 원래 글의 형식(번호 유무, 문단 구성)을 그대로 따르세요.'
  return { prompt: prompt, systemExtra: systemExtra }
}

// 설교 설계도(마인드맵) → 설교문. target 이 있으면 그 가지(예: 본론 2)만 쓴다
function buildMapToDraft({ outline = '', target = '', chars = 7500, passage = '', title = '', lang, bible }) {
  const n = Math.max(300, Math.min(15000, Number(chars) || 7500))
  const bibleRef = bible || (lang === 'en' ? 'ESV' : '개역개정')
  const scope = target
    ? (lang === 'en' ? `Write ONLY the "${target}" part of the sermon (other parts are given for context).` : `설교 전체가 아니라 "${target}" 부분만 쓰세요. 나머지 부분은 흐름을 알기 위한 참고입니다.`)
    : (lang === 'en' ? 'Write the whole sermon from introduction to conclusion.' : '서론부터 결론까지 설교 전체를 쓰세요.')
  const prompt = lang === 'en'
    ? `You are a preacher writing a sermon manuscript from your own sermon map.
${scope}
Length: about ${n} characters.

[Principles]
- Follow the map's order and structure exactly. Each part's main sentence (after the dash) is the center of that part.
- Use the cards under each part (research notes, illustrations, sermon points) as the material; build the text from them.
- Do not add new main points or materials that are not in the map, except natural transitions and brief explanations.
- Write as a spoken sermon manuscript, flowing paragraphs, no numbering or headings.
- Bible version: ${bibleRef}

[Sermon] ${title || ''} (${passage || ''})

[Sermon map]
${outline}`
    : `당신은 자신이 짠 설교 설계도(마인드맵)를 바탕으로 설교 원고를 쓰는 설교자입니다.
${scope}
분량: 약 ${n}자.

[원칙]
- 설계도의 순서와 구조를 그대로 따르세요. 각 부분 이름 뒤의 문장(— 다음)이 그 부분의 대지이며 중심입니다.
- 각 부분 아래 카드(연구 자료·예화·설교 포인트)를 재료로 삼아 살을 붙이세요.
- 설계도에 없는 새 대지나 자료는 더하지 마세요. 자연스러운 이음말과 짧은 설명만 더할 수 있습니다.
- 회중 앞에서 읽는 설교 원고로, "~입니다" 경어체의 이어지는 문단으로 쓰세요. 번호나 소제목은 붙이지 마세요.
- 성경 인용: ${bibleRef}

[설교] ${title || ''} (${passage || ''})

[설교 설계도]
${outline}`
  return { prompt, systemExtra: '' }
}

function buildCrossWords({ draft = '', title = '', passage = '', count = 8, lang, bible }) {
  const n = Math.max(4, Math.min(12, Number(count) || 8))
  const bibleRef = bible || '개역개정'
  const prompt = `설교 원고로 회중이 설교를 들으며 함께 푸는 "설교 십자말풀이"를 만들려고 합니다.
원고에서 십자말풀이의 중심 낱말 ${n}개를 고르세요. 앱이 이 낱말들을 가로세로로 엇갈려 하나의 판으로 잇습니다.

[중심 낱말]
- 설교의 흐름(원고 순서) 그대로 고르세요. 서론의 낱말이 맨 앞, 결론의 낱말이 맨 뒤입니다.
- 그 단락의 주요 낱말, 맥락에서 중요한 낱말, 성경의 낱말(인물·장소·핵심 용어)을 고르세요.
- 한글 2~5글자 명사 하나. 띄어쓰기·문장부호·영어·숫자 없이. 같은 낱말은 한 번만.

[열쇠(clue)]
- 회중이 설교를 들으면 맞힐 수 있도록, 원고의 내용과 문장을 바탕으로 한 문장. 정답 낱말은 열쇠에 쓰지 마세요.
- 성경 구절을 쓰면 ${bibleRef} 표현으로.

[요점(point)]
- 그 낱말이 나온 단락의 요점을 1~2문장으로. 화면에 크게 띄울 글이니 짧고 또렷하게.

[단락(para)]
- 그 낱말이 나온 원고 단락 번호 (원고의 [번호]).

[출력]
설명이나 머리말 없이 JSON 하나만 쓰세요.
{"words":[{"word":"아브라함","clue":"…","point":"…","para":1}]}

[설교] ${title || ''} (${passage || ''})

[원고]
${draft}`
  return { prompt, systemExtra: '' }
}

function buildCrossBridge({ draft = '', title = '', passage = '', grid = [], need = [], exclude = [], count = 30, bible }) {
  const n = Math.max(10, Math.min(50, Number(count) || 30))
  const bibleRef = bible || '개역개정'
  const g = (Array.isArray(grid) ? grid : []).join(', ')
  const nd = (Array.isArray(need) ? need : []).join(', ')
  const ex = (Array.isArray(exclude) ? exclude : []).join(', ')
  const prompt = `설교 십자말풀이 판을 잇는 낱말을 찾습니다. 가로세로 낱말은 같은 글자 한 칸을 함께 써야 엇갈려 이어집니다.

[판의 글자] ${g}
[이어야 할 글자] ${nd || '없음 (판을 더 촘촘하게 할 낱말)'}

[고르는 법]
- 가장 좋은 낱말: [판의 글자] 가운데 한 글자와 [이어야 할 글자] 가운데 한 글자를 함께 가진 낱말.
- 그런 낱말이 모자라면 [판의 글자]나 [이어야 할 글자] 가운데 한 글자 이상을 가진 낱말도 좋습니다.
- 반드시 위 글자 가운데 하나 이상을 그대로(같은 음절로) 가진 낱말이어야 합니다. 받침까지 같아야 합니다.
- 한글 2~4글자 명사 하나. 띄어쓰기·문장부호·영어·숫자 없이.
- 이 설교·본문·성경과 관련된 낱말을 먼저, 모자라면 교회에서 쓰기에 알맞은 일반 낱말도 됩니다.
- 이미 쓴 낱말은 빼세요: ${ex || '없음'}
- ${n}개.

[열쇠(clue)] 원고 내용에 기대어 한 문장으로. 정답 낱말은 쓰지 마세요. 성경 구절은 ${bibleRef} 표현으로.
[요점(point)] 관련된 원고 단락의 요점 1~2문장.
[단락(para)] 관련된 원고 단락 번호 (원고의 [번호]).

[출력]
설명이나 머리말 없이 JSON 하나만 쓰세요.
{"words":[{"word":"…","clue":"…","point":"…","para":1}]}

[설교] ${title || ''} (${passage || ''})

[원고]
${draft}`
  return { prompt, systemExtra: '' }
}

function buildCrossPairs({ draft = '', title = '', passage = '', pairs = [], singles = [], exclude = [], bible }) {
  const bibleRef = bible || '개역개정'
  const ps = (Array.isArray(pairs) ? pairs : []).join('  ')
  const ss = (Array.isArray(singles) ? singles : []).join(', ')
  const ex = (Array.isArray(exclude) ? exclude : []).join(', ')
  const prompt = `설교 십자말풀이 판을 잇는 낱말을 찾습니다.

[글자 짝] ${ps || '없음'}
위 글자 짝(앞글자|뒷글자)마다, 두 글자를 모두 그대로 가진 실제 우리말 낱말이 있으면 하나씩 쓰세요. 글자 순서는 상관없습니다.
- 예: 산|재 → 재산, 과|사 → 사과, 은|혜 → 은혜, 람|사 → 사람
- 받침까지 같은 음절이어야 합니다. 없는 짝은 건너뛰세요. 억지로 만든 말은 쓰지 마세요.
${ss ? `\n[한 글자] ${ss}\n위 글자 가운데 하나를 가진 낱말도 몇 개 더해 주세요 (판을 촘촘하게 할 낱말).\n` : ''}
[고르는 법]
- 한글 2~4글자 명사. 띄어쓰기·문장부호·영어·숫자 없이.
- 같은 짝에 여러 낱말이 가능하면 이 설교·본문·성경과 가까운 낱말, 교회에서 쓰기 알맞은 낱말을 고르세요.
- 이미 쓴 낱말은 빼세요: ${ex || '없음'}
- 모두 합쳐 40개까지.

[열쇠(clue)] 원고 내용에 기대어 한 문장으로. 원고와 관련이 적은 낱말이면 뜻풀이로. 정답 낱말은 쓰지 마세요. 성경 구절은 ${bibleRef} 표현으로.
[요점(point)] 관련된 원고 단락의 요점 1~2문장.
[단락(para)] 관련된 원고 단락 번호 (원고의 [번호]).

[출력]
설명이나 머리말 없이 JSON 하나만 쓰세요.
{"words":[{"word":"재산","pair":"산|재","clue":"…","point":"…","para":1}]}

[설교] ${title || ''} (${passage || ''})

[원고]
${draft}`
  return { prompt, systemExtra: '' }
}

function buildRefineDraft({ draft, lang, bible }) {

  const bibleRef = bible || (lang === 'en' ? 'ESV' : '개역개정')
  const prompt = lang === 'en'
    ? `You are a sermon writing expert.

Below is a sermon draft assembled from multiple research stages. Please refine it into a single, naturally flowing sermon.

[Principles]
- Preserve the original order and core content
- Connect paragraph transitions naturally
- Remove duplicate expressions (keep only once)
- Do not add or delete content arbitrarily
- Ensure it reads as a coherent, well-structured sermon
[Bible version]: ${bibleRef}

[Sermon draft]
${draft}`
    : `당신은 설교 작성 전문가입니다.

아래는 여러 단계에서 작성된 설교 초안입니다. 이 내용을 자연스럽고 유기적으로 흐르는 하나의 설교문으로 다듬어 주세요.

[다듬기 원칙]
- 원래 내용의 순서와 핵심을 최대한 유지할 것
- 단락 간 전환을 자연스럽게 연결할 것
- 중복되는 표현은 한 번만 남길 것
- 임의로 내용을 추가하거나 삭제하지 말 것
- 설교문으로서의 언어 흐름을 갖출 것
[사용 성경]: ${bibleRef}

[설교 초안]
${draft}`

  return { prompt: prompt, systemExtra: '' }
}

// 성서정과 조회 — 짧게 한 번에 (스트리밍 없음, 기본 시스템 지시도 붙이지 않는다)
function buildLectionary({ date, season, bible }) {
  // 교회력 해: 대림절 첫째 주일부터 다음 해로 친다 (2026년 대림절~2027년 = B년)
  //   교회력 해 % 3 → 1=A, 2=B, 0=C (2026=A, 2027=B, 2028=C)
  const [y, m, d] = String(date).split('-').map(Number)
  const t = Date.UTC(y, m - 1, d)
  const churchYear = t >= adventOf(y) ? y + 1 : y
  const cycle = ['C', 'A', 'B'][churchYear % 3]

  const prompt = `개정 공동 성구집(RCL) ${cycle}년 주기를 기준으로, ${date} (${season || '일반 주일'})의 성서정과 본문을 알려주세요.
구약/시편/서신서/복음서 각 1개씩, 성경 장절 형식으로만 간결하게 답하세요. 설명 없이 본문 목록만 작성하세요.
예시 형식: 사 40:1-11 | 시 85:1-2, 8-13 | 막 1:1-8 | 빌 1:3-11
번역본: ${bible || '개역개정성경'}`
  return { prompt, systemExtra: '' }
}

// kind → 지시문 조립기와 요청 방식
const KINDS = {
  cell: { build: buildCell },
  sermonStep: { build: buildSermonStep },
  worshipCombined: { build: buildWorshipCombined },
  dawnCombined: { build: buildDawnCombined },
  inlineCommand: { build: buildInlineCommand },
  selectionEdit: { build: buildSelectionEdit },
  mapToDraft: { build: buildMapToDraft },
  refineDraft: { build: buildRefineDraft },
  crossWords: { build: buildCrossWords, noBaseSystem: true },
  crossBridge: { build: buildCrossBridge, noBaseSystem: true },
  crossPairs: { build: buildCrossPairs, noBaseSystem: true },
  lectionary: { build: buildLectionary, stream: false, maxTokens: 200, noBaseSystem: true },
}

// 앱이 보낸 null 은 "값 없음"으로 — 조립기의 기본값이 쓰이도록 undefined 로 바꾼다
function clean(params) {
  const out = {}
  for (const [k, v] of Object.entries(params || {})) if (v !== null) out[k] = v
  return out
}

/// 요청 → AI 에 보낼 대화와 방식. 모르는 kind 면 null
export function buildRequest(kind, params) {
  const def = KINDS[kind]
  if (!def) return null
  const { prompt, systemExtra, hymns } = def.build(clean(params))
  if (typeof prompt !== 'string' || !prompt) return null
  // 찬송가 목록은 늘 같은 글이라 시스템 지시 앞쪽(기본 지시 바로 뒤)에 둔다 — 앞부분이 매번 같으면 AI 요금 할인(캐시)을 받는다
  const system = [BASE_SYSTEM, hymns ? HYMN_SYSTEM_TEXT() : '', systemExtra || ''].filter(Boolean).join('\n\n')
  const messages = def.noBaseSystem
    ? [{ role: 'user', content: prompt }]
    : [{ role: 'system', content: system }, { role: 'user', content: prompt }]
  return { messages, stream: def.stream !== false, maxTokens: def.maxTokens || 8000 }
}
