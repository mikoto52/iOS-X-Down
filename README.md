# X Down

공개 X(트위터) 게시글에 첨부된 영상을 미리 보고 iPhone 사진 보관함에 저장하는 SwiftUI 앱입니다. iOS 17 이상이 필요합니다.

## 사용법

1. X 게시글 링크를 붙여 넣고 **영상 조회**를 누릅니다.
2. 썸네일을 확인합니다. 영상이 여러 개면 좌우로 넘겨 볼 수 있습니다.
3. **사진 보관함에 저장** 또는 **영상 모두 저장**을 누릅니다. 첫 저장 시 사진 추가 권한을 허용합니다.

영상 파일의 크기를 알 수 있으면 다운로드 중에 진행률을 표시합니다.

## 설치

### Xcode로 빌드

1. 이 저장소를 클론하고 [XDown.xcodeproj](XDown.xcodeproj)를 Xcode에서 엽니다.
2. `XDown` 스킴과 iPhone 또는 iPhone 시뮬레이터를 선택해 실행합니다.
3. 실제 iPhone에 설치할 때는 **Signing & Capabilities**에서 본인의 개발 팀을 선택합니다. 번들 ID를 바꿔야 하면 [project.yml](project.yml)의 `PRODUCT_BUNDLE_IDENTIFIER`를 수정한 뒤 `xcodegen generate`로 프로젝트를 다시 생성할 수 있습니다.

### IPA로 설치

[GitHub Releases](https://github.com/mikoto52/iOS-X-Down/releases)에 서명되지 않은 IPA가 제공되는 경우, [AltStore Classic](https://faq.altstore.io/altstore-classic/altserver)이나 [Sideloadly](https://sideloadly.io/)로 본인의 Apple 계정을 사용해 서명하고 설치할 수 있습니다.

## 영상 조회와 권한

영상 조회에는 [FxEmbed의 공개 FxTwitter 서비스](https://docs.fxembed.com/api/introduction/)를 사용합니다. 조회할 때 게시글 ID를 보내고, 일부 조회 경로에서는 링크의 사용자명도 함께 보냅니다. 영상 파일은 X의 미디어 서버에서 iPhone으로 직접 내려받습니다.

공개 게시글의 MP4 영상이 대상이며, FxTwitter 또는 X의 응답에 따라 조회가 실패할 수 있습니다. 사진 보관함에는 영상 추가 권한만 요청합니다.

X Down은 X Corp.와 제휴하지 않은 비공식 앱입니다. 본인이 올렸거나 저장 권한이 있는 영상에 사용해 주세요.

## 라이선스

X Down의 소스 코드는 [MIT 라이선스](LICENSE)로 공개합니다. 게시글과 영상의 권리는 각 권리자에게 있습니다.
