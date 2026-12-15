import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iwms_private_app/core/network/permission_error.dart';
import 'package:iwms_private_app/data/repositories/api_error_text.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_self_store.dart';

void main() {
  test('saved server image immediately replaces the shared header profile', () {
    final store = SupervisorSelfStore.instance;
    store.clear();
    store.acceptRegistration('ST-1', 'emp_image/old.jpg');
    store.acceptRegistration('ST-1', 'emp_image/new.jpg');
    expect(store.profile.value!.hasRegisteredFace, isTrue);
    expect(store.profile.value!.photoUrl, endsWith('/media/emp_image/new.jpg'));
    store.clear();
    expect(store.profile.value, isNull);
  });

  test('legacy private attendance photo means registered', () {
    final profile =
        SupervisorProfile.fromJson({'photo': 'emp_image/current.jpg'});
    expect(profile.hasRegisteredFace, isTrue);
    expect(profile.photoUrl, endsWith('/media/emp_image/current.jpg'));
  });

  test('explicit registration status and reference take precedence', () {
    final profile = SupervisorProfile.fromJson({
      'photo': 'old.jpg',
      'attendance_reg_image': 'new.jpg',
      'has_registered_face': true,
    });
    expect(profile.photoUrl, endsWith('/media/new.jpg'));
    expect(profile.hasRegisteredFace, isTrue);
    expect(SupervisorProfile.fromJson({'photo': 'null'}).hasRegisteredFace,
        isFalse);
    expect(
        SupervisorProfile.fromJson(
                {'photo': 'staff.jpg', 'has_registered_face': false})
            .hasRegisteredFace,
        isFalse);
  });

  test('escalation rejection retains the actionable server reason', () {
    final request = RequestOptions(path: '/tickets/1/escalate/');
    final error = DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 400,
          data: {
            'detail': 'No further escalation level configured for this ticket.'
          },
        ));
    expect(describeRequestFailure(error),
        'No further escalation level configured for this ticket.');
  });

  test('wrapped inbox permission error identifies the missing section', () {
    final request = RequestOptions(path: '/extra-collection-requests/');
    final error = DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 403,
          data: {
            'detail': 'Permission denied',
            'resource': 'extra-collection-requests',
            'action': 'view'
          },
        ));
    final message = ApiRequestException.fromDio(error).message;
    expect(message, contains('Extra Collection Requests'));
    expect(message, contains('Staff Access Configuration'));
  });
}
