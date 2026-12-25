import { databaseService } from './database';
import { canTryPrisma, isPrismaHealthy, markPrismaHealthy, markPrismaUnhealthy } from './prisma';
import { logger } from '../utils/logger';

export interface DualDbStatus {
  supabase: 'connected' | 'paused_or_unavailable';
  mongodb: 'connected' | 'disconnected';
  activeMode: 'dual_sync' | 'mongodb_fallback' | 'supabase_only' | 'offline';
}

export function isMongoReady(): boolean {
  return databaseService.isReady();
}

export function getDatabaseStatus(): DualDbStatus {
  const supaOk = isPrismaHealthy();
  const mongoOk = isMongoReady();
  let activeMode: DualDbStatus['activeMode'] = 'offline';
  if (supaOk && mongoOk) activeMode = 'dual_sync';
  else if (mongoOk) activeMode = 'mongodb_fallback';
  else if (supaOk) activeMode = 'supabase_only';

  return {
    supabase: supaOk ? 'connected' : 'paused_or_unavailable',
    mongodb: mongoOk ? 'connected' : 'disconnected',
    activeMode,
  };
}

/**
 * Runs a Prisma operation only when Supabase isn't in a paused cooldown window.
 * Automatically degrades cleanly without throwing so MongoDB takes over seamlessly.
 */
export async function tryPrisma<T>(
  operationName: string,
  fn: () => Promise<T>,
  rethrowIfNoMongo = false
): Promise<T | null> {
  if (!canTryPrisma()) {
    if (rethrowIfNoMongo && !isMongoReady()) {
      throw new Error(`Neither Supabase nor MongoDB is available for ${operationName}`);
    }
    return null;
  }

  try {
    const res = await fn();
    markPrismaHealthy();
    return res;
  } catch (err) {
    markPrismaUnhealthy(err);
    logger.debug(`[DualDB] Prisma fallback on '${operationName}' -> using MongoDB`);
    if (rethrowIfNoMongo && !isMongoReady()) {
      throw err;
    }
    return null;
  }
}
