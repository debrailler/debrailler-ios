#!/usr/bin/env python3
"""Exercise the Xcode staging policy without private packages or Apple tools."""
from contextlib import redirect_stdout
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SCRIPTS = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location('stage_models', SCRIPTS / 'stage-models.py')
stage = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(stage)


class StageModelsTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.app, self.out, self.local = [self.root / name for name in ('app', 'output', 'explicit local')]
        self.app.mkdir()
        self.models = self.out / 'Debrailler.app' / 'Models'
        self.env = {'ACTION': 'build', 'CONFIGURATION': 'Debug', 'SRCROOT': str(self.app),
                    'TARGET_BUILD_DIR': str(self.out), 'UNLOCALIZED_RESOURCES_FOLDER_PATH': 'Debrailler.app',
                    'IPHONEOS_DEPLOYMENT_TARGET': '17.0'}
        self.settings = self.app / 'settings.json'
        self.settings.write_text(json.dumps({'printed_model': {'package': 'printed/Print.mlpackage'},
                                             'natural_scene': {'models': {
                                                 'stage1_package': 'sign/StageOne.mlpackage',
                                                 'factorized_package': 'sign/Factorized.mlpackage',
                                                 'hybrid_package': 'sign/HybridSign.mlpackage'}}}))
        self.fixture = patch.object(stage, 'SETTINGS', self.settings)
        self.fixture.start()
        self.addCleanup(self.fixture.stop)

    def model(self, pathname, text='synthetic model'):
        pathname.mkdir(parents=True, exist_ok=True)
        (pathname / 'marker').write_text(text)
        return pathname

    def run_staging(self, env, run):
        with patch.dict(stage.os.environ, env, clear=True), patch.object(stage, 'gate_command', return_value=['synthetic-verifier']), \
             patch.object(stage.subprocess, 'run', side_effect=run), redirect_stdout(io.StringIO()):
            stage.main()

    @staticmethod
    def compile_fixture(command):
        assert command[:3] == ['xcrun', 'coremlc', 'compile'], command
        package, output = map(Path, command[3:5])
        compiled = output / (package.stem + '.mlmodelc')
        compiled.mkdir()
        (compiled / 'marker').write_text((package / 'marker').read_text())

    def test_release_build_install_and_archive_always_require_gate(self):
        cases = [
            {'CONFIGURATION': 'Release', 'ACTION': 'build', 'DEBRAILLER_DISTRIBUTION_BUILD': '0'},
            {'CONFIGURATION': 'Release', 'ACTION': 'build'},
            {'CONFIGURATION': 'Debug', 'ACTION': 'archive', 'DEBRAILLER_DISTRIBUTION_BUILD': '0'},
            {'CONFIGURATION': 'Debug', 'ACTION': 'install', 'DEBRAILLER_DISTRIBUTION_BUILD': '0'},
            {'CONFIGURATION': 'Debug', 'ACTION': 'build', 'DEPLOYMENT_LOCATION': 'YES'},
            {'CONFIGURATION': 'Debug', 'ACTION': 'build', 'DEPLOYMENT_POSTPROCESSING': 'YES'},
            {'CONFIGURATION': 'Debug', 'ACTION': 'build', 'DEBRAILLER_DISTRIBUTION_BUILD': '1'},
            {'CONFIGURATION': 'ReleaseCustom', 'ACTION': 'test'}, {}, {'ACTION': 'build'},
            {'CONFIGURATION': 'Debug'}, {'CONFIGURATION': 'Debug', 'ACTION': 'unknown'},
        ]
        for env in cases:
            with self.subTest(env=env):
                self.assertTrue(stage.distribution_build(env))
        for action in ('build', 'test', 'build-for-testing', 'analyze'):
            self.assertFalse(stage.distribution_build({'CONFIGURATION': 'Debug', 'ACTION': action}))
        with self.assertRaisesRegex(ValueError, 'must be 0 or 1'):
            stage.distribution_build({'DEBRAILLER_DISTRIBUTION_BUILD': 'no'})

    def test_debug_does_not_find_neighbor_models_and_removes_stale_stage(self):
        self.model(self.root / 'debrailler' / 'data' / 'printed' / 'Print.mlpackage', 'never read')
        self.model(self.models / 'Hybrid.mlmodelc', 'stale compiled artifact')
        self.assertTrue(all(path is None for _, _, path, _ in stage.model_paths(self.env)))

        def no_external_command(*args, **kwargs):
            self.fail(f'unexpected subprocess {args!r}')

        self.run_staging(self.env, no_external_command)
        self.assertEqual(list(self.models.iterdir()), [])

    def test_debug_can_compile_only_a_specific_explicit_package(self):
        package = self.model(self.local / 'Explicit Print.mlpackage')
        env = self.env | {'DEBRAILLER_HYBRID_PACKAGE': str(package)}
        calls = []

        def run(command, *, check):
            self.assertTrue(check)
            calls.append(command)
            self.compile_fixture(command)

        self.run_staging(env, run)
        self.assertEqual(len(calls), 1)
        self.assertEqual(Path(calls[0][3]), package)
        self.assertEqual((self.models / 'Hybrid.mlmodelc' / 'marker').read_text(), 'synthetic model')

    def test_debug_rejects_missing_per_role_override(self):
        env = self.env | {'DEBRAILLER_HYBRID_PACKAGE': str(self.local / 'absent.mlpackage')}
        with self.assertRaisesRegex(ValueError, 'printed: expected a Core ML package directory'):
            self.run_staging(env, lambda *args, **kwargs: self.fail('unexpected subprocess'))
        self.assertFalse(self.models.exists())

    def test_release_hold_preflights_before_resolving_models_or_replacing_destination(self):
        self.model(self.models / 'Hybrid.mlmodelc', 'unchanged')
        env = self.env | {'CONFIGURATION': 'Release', 'DEBRAILLER_DISTRIBUTION_BUILD': '0'}
        calls = []

        def run(command, *, check):
            calls.append(command)
            self.assertTrue(check)
            self.assertEqual(command, ['synthetic-verifier', '--preflight'])
            raise subprocess.CalledProcessError(1, command)

        with patch.object(stage, 'model_paths', side_effect=AssertionError('read before release preflight')):
            with self.assertRaises(subprocess.CalledProcessError):
                self.run_staging(env, run)
        self.assertEqual(len(calls), 1)
        self.assertEqual((self.models / 'Hybrid.mlmodelc' / 'marker').read_text(), 'unchanged')

    def test_release_without_explicit_models_stays_closed_after_preflight(self):
        calls = []
        env = self.env | {'CONFIGURATION': 'Release'}
        with self.assertRaisesRegex(ValueError, 'explicit model root or package paths'):
            self.run_staging(env, lambda command, *, check: calls.append(command))
        self.assertEqual(calls, [['synthetic-verifier', '--preflight']])
        self.assertFalse(self.out.exists())

    def test_release_validates_exact_snapshots_before_compile(self):
        env = self.env | {'CONFIGURATION': 'Release', 'DEBRAILLER_MODEL_ROOT': str(self.local)}
        packages = stage.model_paths(env)
        for _, _, package, _ in packages:
            self.model(package, 'approved synthetic bytes')
        calls, verified = [], set()

        def run(command, *, check):
            self.assertTrue(check)
            calls.append(command)
            if command[:2] == ['synthetic-verifier', '--package']:
                for item in command[2::2]:
                    _, pathname = item.split('=', 1)
                    snapshot = Path(pathname)
                    self.assertFalse(snapshot.is_relative_to(self.local))
                    self.assertEqual((snapshot / 'marker').read_text(), 'approved synthetic bytes')
                    verified.add(snapshot)
                for _, _, package, _ in packages:
                    (package / 'marker').write_text('mutated after verification')
            elif command[0] == 'xcrun':
                self.assertIn(Path(command[3]), verified)
                self.compile_fixture(command)
            else:
                self.assertEqual(command, ['synthetic-verifier', '--preflight'])

        self.run_staging(env, run)
        self.assertEqual(len(calls), 6)
        self.assertEqual(len(verified), 4)
        for _, name, _, _ in packages:
            self.assertEqual((self.models / (name + '.mlmodelc') / 'marker').read_text(), 'approved synthetic bytes')

    def test_release_missing_or_rejected_package_never_replaces_existing_models(self):
        self.model(self.models / 'Hybrid.mlmodelc', 'unchanged')
        env = self.env | {'CONFIGURATION': 'Release', 'DEBRAILLER_MODEL_ROOT': str(self.local)}
        calls = []
        with self.assertRaisesRegex(ValueError, 'missing or symlinked'):
            self.run_staging(env, lambda command, *, check: calls.append(command))
        self.assertEqual(calls, [['synthetic-verifier', '--preflight']])
        for _, _, package, _ in stage.model_paths(env):
            self.model(package)

        def refuse(command, *, check):
            if command[:2] == ['synthetic-verifier', '--package']:
                raise subprocess.CalledProcessError(1, command)
            self.assertEqual(command, ['synthetic-verifier', '--preflight'])

        with self.assertRaises(subprocess.CalledProcessError):
            self.run_staging(env, refuse)
        self.assertEqual((self.models / 'Hybrid.mlmodelc' / 'marker').read_text(), 'unchanged')


if __name__ == '__main__':
    unittest.main()
