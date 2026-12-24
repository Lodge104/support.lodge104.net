// CloudFront Function (viewer-request):
//  - 301 www.<host> -> <host>, keeping the path and query string;
//  - sets X-Viewer-Ip to the viewer's address (overwriting anything the
//    client sent). Apache's mod_remoteip uses it as the client IP, since the
//    ALB's X-Forwarded-For ends in a CloudFront edge address.
function handler(event) {
  var request = event.request;
  var host = request.headers.host && request.headers.host.value;

  if (host && host.indexOf('www.') === 0) {
    var qs = [];
    for (var key in request.querystring) {
      var param = request.querystring[key];
      if (param.multiValue) {
        param.multiValue.forEach(function (v) {
          qs.push(key + (v.value ? '=' + v.value : ''));
        });
      } else {
        qs.push(key + (param.value ? '=' + param.value : ''));
      }
    }
    return {
      statusCode: 301,
      statusDescription: 'Moved Permanently',
      headers: {
        location: {
          value: 'https://' + host.substring(4) + request.uri + (qs.length ? '?' + qs.join('&') : ''),
        },
      },
    };
  }

  request.headers['x-viewer-ip'] = { value: event.viewer.ip };
  return request;
}
