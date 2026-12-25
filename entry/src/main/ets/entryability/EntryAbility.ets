import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { fileIo } from '@kit.CoreFileKit';

const TAG: string = 'Ledger';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'onCreate');
    // 库还没打开，这时候换文件最安全
    this.applyPendingDbRestore();
  }

  /**
   * 整库还原：换机、误删、重装后拿备份的 ledger.db 盖回去。
   * 三个来源依次试：cache 目录、files 目录、安装包里带的 rawfile。
   * 盖完写一个标记，避免每次启动都盖一遍把新数据冲掉。
   */
  private applyPendingDbRestore(): void {
    const flag: string = this.context.filesDir + '/db-restored.flag';
    try {
      if (fileIo.accessSync(flag)) {
        return;
      }
    } catch (e) {
      // 还没还原过
    }
    const spots: string[] = [this.context.cacheDir + '/restore.db', this.context.filesDir + '/restore.db'];
    for (let i = 0; i < spots.length; i++) {
      try {
        if (!fileIo.accessSync(spots[i])) {
          continue;
        }
      } catch (e) {
        continue;
      }
      try {
        const src = fileIo.openSync(spots[i], fileIo.OpenMode.READ_ONLY);
        const size: number = fileIo.statSync(src.fd).size;
        const buf: ArrayBuffer = new ArrayBuffer(size);
        const read: number = fileIo.readSync(src.fd, buf);
        fileIo.closeSync(src);
        if (read > 0 && this.saveDb(buf.slice(0, read))) {
          this.markRestored(flag);
          return;
        }
      } catch (e) {
        hilog.error(0x0000, TAG, 'restore from %{public}s failed', spots[i]);
      }
    }
    // 兜底：装机包里带一份库
    try {
      const data: Uint8Array = this.context.resourceManager.getRawFileContentSync('restore.db');
      if (data !== undefined && data !== null && data.byteLength > 0) {
        const cut: ArrayBuffer = data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength);
        if (this.saveDb(cut)) {
          this.markRestored(flag);
        }
      }
    } catch (e) {
      // 包里没有这份文件，正常情况
    }
  }

  /** 覆盖数据库主文件，顺带清掉会把旧页盖回来的伴生文件 */
  private saveDb(bytes: ArrayBuffer): boolean {
    // databaseDir 本身已经带一级 entry，库在它下面的 rdb 里
    let dir: string = this.context.databaseDir + '/rdb';
    try {
      if (!fileIo.accessSync(dir)) {
        dir = this.context.databaseDir + '/entry/rdb';
      }
    } catch (e) {
      dir = this.context.databaseDir + '/entry/rdb';
    }
    const dst: string = dir + '/ledger.db';
    hilog.info(0x0000, TAG, 'db dst=%{public}s', dst);
    try {
      fileIo.mkdirSync(dir, true);
    } catch (e) {
      // 已存在
    }
    const extras: string[] = ['-wal', '-shm', '-dwr', '-compare'];
    for (let i = 0; i < extras.length; i++) {
      try {
        fileIo.unlinkSync(dst + extras[i]);
      } catch (e) {
        hilog.warn(0x0000, TAG, 'unlink %{public}s failed', extras[i]);
      }
    }
    try {
      const out = fileIo.openSync(dst,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(out.fd, bytes);
      fileIo.fsyncSync(out.fd);
      fileIo.closeSync(out);
      const real: number = fileIo.statSync(dst).size;
      hilog.info(0x0000, TAG, 'db restored, bytes=%{public}d, onDisk=%{public}d', bytes.byteLength, real);
      return true;
    } catch (e) {
      hilog.error(0x0000, TAG, 'db write failed: %{public}s', JSON.stringify(e));
      return false;
    }
  }

  private markRestored(flag: string): void {
    try {
      const f = fileIo.openSync(flag, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
      fileIo.writeSync(f.fd, 'done');
      fileIo.closeSync(f);
    } catch (e) {
      // 标记写不进去也不影响本次还原
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err && err.code) {
        hilog.error(0x0000, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(0x0000, TAG, 'content loaded');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(0x0000, TAG, 'onWindowStageDestroy');
  }

  onForeground(): void {
  }

  onBackground(): void {
  }

  onDestroy(): void {
  }
}
