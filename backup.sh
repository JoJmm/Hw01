#!/bin/bash
# =============================================================================
# 사용법: ./backup.sh [대상디렉터리] [경과일수]
# =============================================================================

set -euo pipefail

# -----------------------------------------------------------------------------
# 1. 설정
# -----------------------------------------------------------------------------
BACKUP_DIR="$HOME/backup_archive"
TARGET_DIR="${1:-.}"
DAYS="${2:-30}"

# 백업 보관 주기 (이 기간이 지난 과거 백업 압축 파일은 자동 삭제됩니다)
RETENTION_DAYS=100

DATE_STR=$(date +"%Y%m%d_%H%M%S")
ARCHIVE_NAME="backup_${DATE_STR}.tar.gz"
ARCHIVE_PATH="${BACKUP_DIR}/${ARCHIVE_NAME}"
LOG_FILE="${BACKUP_DIR}/backup.log"

# -----------------------------------------------------------------------------
# 2. 로그 함수 정의
# -----------------------------------------------------------------------------
log() {
    local LEVEL="$1"
    local MSG="$2"
    local TIMESTAMP
    TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")
    echo "[${TIMESTAMP}] [${LEVEL}] ${MSG}" | tee -a "$LOG_FILE"
}

# -----------------------------------------------------------------------------
# 3. 대상 디렉터리 유효성 검사 및 절대 경로 변환
# -----------------------------------------------------------------------------
if [ ! -d "$TARGET_DIR" ]; then
    echo "오류: 대상 디렉터리 '$TARGET_DIR'가 존재하지 않습니다."
    exit 1
fi

TARGET_DIR=$(realpath "$TARGET_DIR")
BACKUP_DIR=$(realpath -m "$BACKUP_DIR")

# -----------------------------------------------------------------------------
# 4. 백업 디렉터리 생성
# -----------------------------------------------------------------------------
mkdir -p "$BACKUP_DIR"

# -----------------------------------------------------------------------------
# 5. BACKUP_DIR가 TARGET_DIR 하위인지 확인 (무한 루프 방지)
# -----------------------------------------------------------------------------
if [[ "$BACKUP_DIR" == "$TARGET_DIR" || "$BACKUP_DIR" == "$TARGET_DIR/"* ]]; then
    log "WARN" "백업 디렉터리가 대상 디렉터리 하위에 있습니다. 탐색에서 제외합니다."
    EXCLUDE_BACKUP=true
    
    # 상대 경로 탐색을 위해 제외할 경로를 조합 (예: /home/user -> ./backup_archive)
    REL_EXCLUDE=".${BACKUP_DIR#$TARGET_DIR}"
else
    EXCLUDE_BACKUP=false
fi

# -----------------------------------------------------------------------------
# 6. 대상 디렉터리로 이동 (상대 경로 압축을 위함)
# -----------------------------------------------------------------------------
cd "$TARGET_DIR" || { log "ERROR" "디렉터리 이동 실패: $TARGET_DIR"; exit 1; }

# -----------------------------------------------------------------------------
# 7. 백업 대상 파일 존재 여부 확인
# -----------------------------------------------------------------------------
log "INFO" "탐색 시작 (디렉터리: $TARGET_DIR, 기준: ${DAYS}일 경과)"

if [ "$EXCLUDE_BACKUP" = true ]; then
    FILE_COUNT=$(find . -type f -mtime +"$DAYS" -not -path "${REL_EXCLUDE}/*" | wc -l)
else
    FILE_COUNT=$(find . -type f -mtime +"$DAYS" | wc -l)
fi

if [ "$FILE_COUNT" -eq 0 ]; then
    log "INFO" "백업할 파일이 없습니다."
    exit 0
fi

log "INFO" "총 ${FILE_COUNT}개 파일 백업 예정"

# -----------------------------------------------------------------------------
# 8. 압축 백업 실행 (상대 경로 기준)
# -----------------------------------------------------------------------------
log "INFO" "압축 백업 시작: $ARCHIVE_PATH"

if [ "$EXCLUDE_BACKUP" = true ]; then
    find . -type f -mtime +"$DAYS" -not -path "${REL_EXCLUDE}/*" -print0 \
        | tar -czf "$ARCHIVE_PATH" --null -T -
else
    find . -type f -mtime +"$DAYS" -print0 \
        | tar -czf "$ARCHIVE_PATH" --null -T -
fi

# -----------------------------------------------------------------------------
# 9. 아카이브 무결성 검증 및 원본 파일 삭제
# -----------------------------------------------------------------------------
log "INFO" "아카이브 무결성 검증 중..."

if tar -tzf "$ARCHIVE_PATH" > /dev/null 2>&1; then
    ARCHIVE_SIZE=$(du -sh "$ARCHIVE_PATH" | cut -f1)
    log "INFO" "백업 완료: $ARCHIVE_PATH (크기: ${ARCHIVE_SIZE})"
    
    log "INFO" "원본 파일 삭제 중..."
    if [ "$EXCLUDE_BACKUP" = true ]; then
        find . -type f -mtime +"$DAYS" -not -path "${REL_EXCLUDE}/*" -exec rm -f {} +
    else
        find . -type f -mtime +"$DAYS" -exec rm -f {} +
    fi
    log "INFO" "원본 파일 삭제 완료 (${FILE_COUNT}개)"
else
    log "ERROR" "아카이브 검증 실패. 불완전한 파일을 삭제합니다."
    rm -f "$ARCHIVE_PATH"
    exit 1
fi

# -----------------------------------------------------------------------------
# 10. 오래된 백업 아카이브 삭제 기능 (추가됨)
# -----------------------------------------------------------------------------
log "INFO" "오래된 백업 아카이브 정리 확인 (보관 기준: ${RETENTION_DAYS}일)"
OLD_COUNT=$(find "$BACKUP_DIR" -type f -name "backup_*.tar.gz" -mtime +"$RETENTION_DAYS" | wc -l)
find "$BACKUP_DIR" -type f -name "backup_*.tar.gz" -mtime +"$RETENTION_DAYS" -exec rm -f {} +
log "INFO" "${RETENTION_DAYS}일 기준 오래된 백업 파일 정리 완료 (${OLD_COUNT}개 삭제)"

log "INFO" "===== 백업 작업 정상 종료 ====="
