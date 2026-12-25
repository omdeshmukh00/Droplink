import { Request, Response, NextFunction } from 'express';
import { HttpStatusCodes } from '../constants/httpStatusCodes';
import { systemService, TransferMode } from '../modules/system/system.service';

export function requireModeEnabled(mode: TransferMode) {
  return async (_req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const check = await systemService.isModeBlocked(mode);
      if (check.blocked) {
        res.status(HttpStatusCodes.SERVICE_UNAVAILABLE).json({
          success: false,
          code: 'MAINTENANCE_MODE',
          mode,
          message: check.message,
          error: { message: check.message },
        });
        return;
      }
      next();
    } catch {
      next();
    }
  };
}
