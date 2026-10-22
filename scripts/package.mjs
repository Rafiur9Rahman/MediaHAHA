import { packager } from '@electron/packager';
const paths = await packager({
  dir: '.', name: 'MediaHAHA', platform: 'win32', arch: 'x64', out: 'release', overwrite: true,
  ignore: [/^\/(tests|dist|release|artifacts|scripts|tools|vendor|runtime)(\/|$)/, /^\/MediaHAHA\.exe$/],
  extraResource: ['runtime'],
});
console.log('Packaged:', paths.join(', '));
