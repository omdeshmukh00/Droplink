import { Router } from 'express';
import { adminController } from './admin.controller';
import { requireAdminAuth, requireRoles } from './admin.middleware';

const router = Router();

// Public Auth Routes
router.post('/auth/login', adminController.loginPassword);
router.post('/auth/request-otp', adminController.requestLoginOtp);
router.post('/auth/login-otp', adminController.loginOtp);
router.post('/auth/login-totp', adminController.loginTotp);
router.post('/auth/forgot-password', adminController.forgotPassword);
router.post('/auth/reset-password', adminController.resetPassword);

// Public Invitation Routes
router.get('/invites/:token', adminController.getInvite);
router.post('/invites/:token/accept', adminController.acceptInvite);

// Protected Dashboard & Settings
router.use(requireAdminAuth);
router.get('/dashboard', adminController.getDashboard);
router.patch(
  '/settings',
  requireRoles(['MAIN_ADMIN', 'ADMIN', 'MANAGER']),
  adminController.updateSettings
);
router.get('/audit-logs', adminController.getAuditLogs);

// Profile & Security Settings
router.get('/profile', adminController.getProfile);
router.post('/profile/password/request-otp', adminController.requestPasswordChangeOtp);
router.post('/profile/password', adminController.changePassword);
router.post('/profile/totp/setup', adminController.setupTotp);
router.post('/profile/totp/verify', adminController.verifyTotpSetup);
router.post('/profile/totp/disable', adminController.disableTotp);
router.post('/profile/leave', adminController.leavePosition);

// Main Admin Team Controls
router.get('/users', requireRoles(['MAIN_ADMIN']), adminController.listUsers);
router.post('/users/invite', requireRoles(['MAIN_ADMIN']), adminController.inviteUser);
router.patch('/users/:id/role', requireRoles(['MAIN_ADMIN']), adminController.updateUserRole);
router.post('/users/:id/ban', requireRoles(['MAIN_ADMIN']), adminController.banUser);
router.post('/users/:id/unban', requireRoles(['MAIN_ADMIN']), adminController.unbanUser);
router.delete('/users/:id', requireRoles(['MAIN_ADMIN']), adminController.kickUser);

export const adminRoutes = router;
