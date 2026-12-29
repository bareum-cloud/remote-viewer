import Foundation

// 저장 상태       | 값             | 없음                         | 못 읽음
// 서버 목록       | 목록 사용       | 기존 서버 복원 중이면 보류, 그 밖에는 빈 목록 | 복구 보류, 손상만 격리
// 복원 기록       | 되돌림          | 정상                         | 기록 보존, 복구 보류
// 시도 기록       | 대기 유지       | 새 기록                      | 재시도, 손상은 60초 대기 중 직접 입력에 성공한 호스트만 재개
// 기존 접속 코드  | 백업과 대조     | 채움                         | 별도 선택 전까지 그대로 둠
enum SavedState<Value> {
    case value(Value)
    case missing
    case unreadable(Error)
}

func readSaved<Value>(_ read: () throws -> Value?) -> SavedState<Value> {
    do {
        guard let value = try read() else { return .missing }
        return .value(value)
    } catch {
        return .unreadable(error)
    }
}

// 파일이 없다는 오류만 없음으로 바꾼다. 키체인 조회와 형식 오류에는 적용하지 않는다.
func savedData(at file: URL) throws -> Data? {
    do { return try Data(contentsOf: file) }
    catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
}
