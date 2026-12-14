import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { BulkService } from '../services/bulk.service';

describe('BulkService participant lifecycle & deduplication', () => {
  it('deduplicates active rows for same socketId on joinBulkSession', async () => {
    let updateManyCalled = false;
    const now = new Date();

    const mockPrisma = {
      bulkSession: {
        findFirst: async () => ({
          id: 'db_sess_1',
          sessionId: 'bulk_sess_1',
          bulkCode: '646247007',
          status: 'ACTIVE',
          hostSocketId: 'host_sock',
          lastHostHeartbeat: now,
          createdAt: now,
          updatedAt: now,
          closedAt: null,
          participantCount: 1,
          maxParticipants: 50,
          settings: { autoVerify: true, requireHostVerification: false },
        }),
        update: async () => ({
          id: 'db_sess_1',
          sessionId: 'bulk_sess_1',
          bulkCode: '646247007',
          status: 'ACTIVE',
          hostSocketId: 'host_sock',
          lastHostHeartbeat: now,
          createdAt: now,
          updatedAt: now,
          closedAt: null,
          participantCount: 1,
          maxParticipants: 50,
          settings: { autoVerify: true, requireHostVerification: false },
        }),
      },
      bulkParticipant: {
        updateMany: async () => {
          updateManyCalled = true;
          return { count: 1 };
        },
        create: async () => ({
          id: 'p_db_2',
          participantId: 'part_2',
          sessionId: 'bulk_sess_1',
          displayName: 'devil',
          socketId: 'sock_student_1',
          joinedAt: now,
          lastSeenAt: now,
          status: 'CONNECTED',
          filesUploaded: 0,
          totalBytesUploaded: BigInt(0),
          createdAt: now,
          updatedAt: now,
        }),
        count: async () => 1,
      },
    };

    const service = new BulkService(mockPrisma as never);
    const result = await service.joinBulkSession('646247007', 'devil', 'sock_student_1');

    assert.equal(updateManyCalled, true);
    assert.equal(result.session.participantCount, 1);
    assert.equal(result.participant.displayName, 'devil');
  });

  it('markParticipantLeft marks CONNECTED participant LEFT and recounts active participants', async () => {
    const now = new Date();
    let updatedCountQuery = false;

    const mockPrisma = {
      bulkParticipant: {
        findFirst: async () => ({
          id: 'p_db_1',
          participantId: 'part_1',
          sessionId: 'bulk_sess_1',
          displayName: 'devil',
          socketId: 'sock_1',
          joinedAt: now,
          lastSeenAt: now,
          status: 'CONNECTED',
          filesUploaded: 0,
          totalBytesUploaded: BigInt(0),
          createdAt: now,
          updatedAt: now,
        }),
        updateMany: async () => ({ count: 1 }),
        count: async () => 0,
      },
      bulkSession: {
        updateMany: async (args: { data?: { participantCount?: number } }) => {
          updatedCountQuery = args?.data?.participantCount === 0;
          return { count: 1 };
        },
      },
    };

    const service = new BulkService(mockPrisma as never);
    const left = await service.markParticipantLeft({
      sessionId: 'bulk_sess_1',
      participantId: 'part_1',
      socketId: 'sock_1',
    });

    assert.equal(left?.participantId, 'part_1');
    assert.equal(updatedCountQuery, true);
  });

  it('pruneDisconnectedParticipants closes stale CONNECTED rows absent from active room sockets', async () => {
    let prunedIds: string[] = [];

    const mockPrisma = {
      bulkParticipant: {
        findMany: async () => [
          { id: 'stale_1', socketId: 'sock_gone' },
          { id: 'alive_1', socketId: 'sock_here' },
        ],
        updateMany: async (args: { where?: { id?: { in?: string[] } } }) => {
          prunedIds = args?.where?.id?.in || [];
          return { count: prunedIds.length };
        },
        count: async () => 1,
      },
      bulkSession: {
        updateMany: async () => ({ count: 1 }),
      },
    };

    const service = new BulkService(mockPrisma as never);
    const count = await service.pruneDisconnectedParticipants('bulk_sess_1', ['sock_here']);

    assert.equal(count, 1);
    assert.deepEqual(prunedIds, ['stale_1']);
  });
});
