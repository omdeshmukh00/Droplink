import { Request, Response, NextFunction } from 'express';
import { HttpStatusCodes } from '../../constants/httpStatusCodes';
import { AdminRoleType } from '../../models/adminUser.model';
import { adminRepository, AdminUserRecord } from './admin.repository';
import { adminService } from './admin.service';

export interface AuthenticatedAdminRequest extends Request {
  adminUser?: AdminUserRecord;
}

export async function requireAdminAuth(
  req: AuthenticatedAdminRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  const authHeader = (req.headers.authorization || '').trim();
  const bearerToken = authHeader.startsWith('Bearer ')
    ? authHeader.slice(7).trim()
    : '';

  if (!bearerToken) {
    res.status(HttpStatusCodes.UNAUTHORIZED).json({
      success: false,
      message: 'Authentication required. Please log in to DropLink Admin.',
    });
    return;
  }

  try {
    const payload = adminService.verifyJwt(bearerToken);
    const liveUser = await adminRepository.findUserByEmail(payload.email);

    if (!liveUser || liveUser.status !== 'ACTIVE') {
      res.status(HttpStatusCodes.UNAUTHORIZED).json({
        success: false,
        message: liveUser
          ? `Your admin session is no longer active (status: ${liveUser.status}).`
          : 'Admin account no longer exists.',
      });
      return;
    }

    req.adminUser = liveUser;
    next();
  } catch {
    res.status(HttpStatusCodes.UNAUTHORIZED).json({
      success: false,
      message: 'Session expired or invalid token. Please sign in again.',
    });
  }
}

export function requireRoles(allowedRoles: AdminRoleType[]) {
  return (req: AuthenticatedAdminRequest, res: Response, next: NextFunction): void => {
    const user = req.adminUser;
    if (!user) {
      res.status(HttpStatusCodes.UNAUTHORIZED).json({
        success: false,
        message: 'Authentication required.',
      });
      return;
    }

    if (user.isMainAdmin || allowedRoles.includes(user.role)) {
      next();
      return;
    }

    res.status(HttpStatusCodes.FORBIDDEN).json({
      success: false,
      message: `Insufficient permissions. Requires one of: ${allowedRoles.join(', ')}.`,
    });
  };
}
