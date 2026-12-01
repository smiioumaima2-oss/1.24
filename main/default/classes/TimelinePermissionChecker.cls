/**
 * TimelinePermissionChecker
 *
 * @description Checks Timeline custom permissions for the running user.
 *
 * FeatureManagement.checkPermission evaluates the custom permission already
 * assigned to the current user (profile, permission set, or permission set group).
 * It does not query setup objects and does not require View Setup and Configuration
 * or View All Data.
 *
 * A previous SOQL implementation queried CustomPermission, PermissionSetAssignment
 * and SetupEntityAccess WITH SECURITY_ENFORCED. Those setup objects are readable
 * only with View Setup and Configuration. View All Data satisfies that requirement,
 * so the check succeeded for administrators and failed for a user who only had
 * Timeline User. The exception was caught and stored as "no access", and every
 * controller then rejected the user.
 *
 * The permission result is cached for the current transaction only. A new request
 * evaluates the permission again. Nothing in this class expires or revokes access
 * on its own.
 *
 * Inside this package, pass the custom permission developer name without a namespace.
 *
 * @author Timeline Plugin
 * @version 1.1
 */
public with sharing class TimelinePermissionChecker {

    private static final String TIMELINE_ADMIN_PERMISSION = 'Timeline_Admin_Access';
    private static final String TIMELINE_USER_PERMISSION = 'Timeline_User_Access';

    // Transaction-scoped only. Cleared when the request ends.
    private static Map<String, Boolean> permissionCache = new Map<String, Boolean>();

    @TestVisible
    private static Boolean forcePermissionCheck = false;

    @TestVisible
    private static Boolean simulateNoAccess = false;

    /**
     * @description Throws if the running user has neither Timeline Admin nor Timeline User access.
     * @throws AuraHandledException if the user has no Timeline access
     */
    public static void enforceTimelineAccess() {
        if (Test.isRunningTest() && !forcePermissionCheck) {
            return;
        }

        if (Test.isRunningTest() && simulateNoAccess) {
            throw new AuraHandledException('Access denied. You must have Timeline Admin or Timeline User permission set assigned to access this feature.');
        }

        if (!hasTimelineAccess()) {
            throw new AuraHandledException('Access denied. You must have Timeline Admin or Timeline User permission set assigned to access this feature.');
        }
    }

    /**
     * @description True when the running user has the named custom permission.
     * Does not read setup objects and does not require View All Data.
     * @param permissionName Developer name of the custom permission, without namespace
     * @return true when the permission is enabled for the running user
     */
    public static Boolean hasCustomPermission(String permissionName) {
        if (String.isBlank(permissionName)) {
            return false;
        }
        if (permissionCache.containsKey(permissionName)) {
            return permissionCache.get(permissionName);
        }

        Boolean hasPermission = FeatureManagement.checkPermission(permissionName);
        permissionCache.put(permissionName, hasPermission);
        return hasPermission;
    }

    /**
     * @description True when the running user has Timeline_Admin_Access.
     * @return true if the user has Timeline admin access
     */
    public static Boolean hasTimelineAdminAccess() {
        return hasCustomPermission(TIMELINE_ADMIN_PERMISSION);
    }

    /**
     * @description True when the running user has Timeline_User_Access.
     * @return true if the user has Timeline user access
     */
    public static Boolean hasTimelineUserAccess() {
        return hasCustomPermission(TIMELINE_USER_PERMISSION);
    }

    /**
     * @description True when the running user has Timeline admin or Timeline user access.
     * @return true if the user can use Timeline features
     */
    public static Boolean hasTimelineAccess() {
        if (Test.isRunningTest() && simulateNoAccess) {
            return false;
        }
        return hasTimelineAdminAccess() || hasTimelineUserAccess();
    }
}