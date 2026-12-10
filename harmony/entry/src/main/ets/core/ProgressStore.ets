import { relationalStore } from '@kit.ArkData';

const CONFIG: relationalStore.StoreConfig = {
  name: 'space_odyssey.db',
  securityLevel: relationalStore.SecurityLevel.S3
};
const TABLE_SQL: string = 'CREATE TABLE IF NOT EXISTS progress (' +
  'accountKey TEXT NOT NULL, levelId TEXT NOT NULL, completedAt INTEGER NOT NULL, ' +
  'quaternion TEXT NOT NULL, PRIMARY KEY (accountKey, levelId))';
const POSE_SQL: string = 'CREATE TABLE IF NOT EXISTS pose (' +
  'accountKey TEXT NOT NULL, levelId TEXT NOT NULL, quaternion TEXT NOT NULL, ' +
  'updatedAt INTEGER NOT NULL, PRIMARY KEY (accountKey, levelId))';

export async function loadPose(ctx: Context, accountKey: string, levelId: string): Promise<string> {
  const store: relationalStore.RdbStore = await relationalStore.getRdbStore(ctx, CONFIG);
  await store.executeSql(POSE_SQL);
  const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('pose');
  predicates.equalTo('accountKey', accountKey).equalTo('levelId', levelId);
  const rows: relationalStore.ResultSet = await store.query(predicates);
  const value: string = rows.goToFirstRow() ? rows.getString(rows.getColumnIndex('quaternion')) : '';
  rows.close();
  return value;
}

export async function savePose(ctx: Context, accountKey: string, levelId: string, quaternion: string): Promise<void> {
  const store: relationalStore.RdbStore = await relationalStore.getRdbStore(ctx, CONFIG);
  await store.executeSql(POSE_SQL);
  const transaction = await store.createTransaction();
  try {
    await transaction.insert('pose', { accountKey:accountKey, levelId:levelId,
      quaternion:quaternion, updatedAt:Date.now() }, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    await transaction.commit();
  } catch (error) {
    await transaction.rollback();
    throw new Error(String(error));
  }
}

export async function loadCompleted(ctx: Context, accountKey: string, levelId: string): Promise<boolean> {
  const store: relationalStore.RdbStore = await relationalStore.getRdbStore(ctx, CONFIG);
  await store.executeSql(TABLE_SQL);
  const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('progress');
  predicates.equalTo('accountKey', accountKey).equalTo('levelId', levelId);
  const rows: relationalStore.ResultSet = await store.query(predicates);
  const found: boolean = rows.rowCount > 0;
  rows.close();
  return found;
}

export async function listCompleted(ctx: Context, accountKey: string): Promise<string[]> {
  const store: relationalStore.RdbStore = await relationalStore.getRdbStore(ctx, CONFIG);
  await store.executeSql(TABLE_SQL);
  const predicates = new relationalStore.RdbPredicates('progress');
  predicates.equalTo('accountKey', accountKey);
  const rows = await store.query(predicates, ['levelId']);
  try {
    const ids: string[] = [];
    const column = rows.getColumnIndex('levelId');
    while (rows.goToNextRow()) ids.push(rows.getString(column));
    return ids;
  } finally {
    rows.close();
  }
}

export async function completeOnce(ctx: Context, accountKey: string, levelId: string, quaternion: string): Promise<boolean> {
  const store: relationalStore.RdbStore = await relationalStore.getRdbStore(ctx, CONFIG);
  await store.executeSql(TABLE_SQL);
  if (await loadCompleted(ctx, accountKey, levelId)) return false;
  const transaction = await store.createTransaction();
  try {
    const rowId: number = await transaction.insert('progress', {
      accountKey: accountKey, levelId: levelId,
      completedAt: Date.now(), quaternion: quaternion
    }, relationalStore.ConflictResolution.ON_CONFLICT_IGNORE);
    await transaction.commit();
    return rowId >= 0;
  } catch (error) {
    await transaction.rollback();
    throw new Error(String(error));
  }
}
