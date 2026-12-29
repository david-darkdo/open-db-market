import { afterEach, describe, expect, it, vi } from 'vitest';
import type { ComponentProps } from 'react';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { FileDropzone } from '@/components/FileDropzone';
import { runUploadBatch } from '@/lib/upload-batch';
import { PHOTO_FORMATS_ERROR, validateUploadRequest } from '@/lib/media-policy';

afterEach(cleanup);
const photo = (name = 'photo.jpg', size = 1) => new File([new Uint8Array(size)], name, { type: 'image/jpeg', lastModified: 1 });
const setup = (props: Partial<ComponentProps<typeof FileDropzone>> = {}) => render(<FileDropzone title="Product photos" guidance="JPG · 10 MB" accept="image/jpeg" multiple validate={file => validateUploadRequest('listing', file)} onFiles={vi.fn()} {...props} />);
const input = () => screen.getByLabelText('Product photos');
const drop = (element: Element, files: File[], types = ['Files']) => fireEvent.drop(element, { dataTransfer: { files, types } });

describe('file selection and recovery', () => {
  it('rejects unsupported, oversized and empty files without rejecting a valid sibling', async () => {
    const onFiles = vi.fn(); setup({ onFiles });
    const good = photo();
    fireEvent.change(input(), { target: { files: [new File(['a'], 'bad.mp4', { type: 'video/mp4' }), photo('large.jpg', 10485761), photo('empty.jpg', 0), good] } });
    await waitFor(() => expect(onFiles).toHaveBeenCalledWith([good], expect.any(Function)));
    expect(screen.getByText(PHOTO_FORMATS_ERROR)).toBeInTheDocument();
    expect(screen.getByText('Photo must be 10 MB or smaller.')).toBeInTheDocument();
    expect(screen.getByText('The file is empty.')).toBeInTheDocument();
  });

  it('skips duplicate selections within a batch but permits an explicit later retry', async () => {
    const onFiles = vi.fn(async (files, report) => files.forEach((file: File) => report(file, { state: 'uploaded' })));
    setup({ onFiles }); const file = photo();
    fireEvent.change(input(), { target: { files: [file, file] } });
    await waitFor(() => expect(onFiles).toHaveBeenCalledTimes(1));
    expect(onFiles.mock.calls[0]?.[0]).toEqual([file]);
    expect(screen.getByText('Duplicate selection skipped.')).toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole('button')).toBeEnabled());
    expect((input() as HTMLInputElement).value).toBe('');
    fireEvent.change(input(), { target: { files: [file] } });
    await waitFor(() => expect(onFiles).toHaveBeenCalledTimes(2));
  });

  it('rejects multiple files for a single-photo role without silently selecting one', () => {
    const onFiles = vi.fn(); setup({ multiple: false, onFiles });
    drop(screen.getByRole('button').parentElement as Element, [photo('one.jpg'), photo('two.jpg')]);
    expect(onFiles).not.toHaveBeenCalled();
    expect(screen.getByRole('alert')).toHaveTextContent('Choose one file at a time.');
  });

  it('ignores empty drops and disabled selection', () => {
    const onFiles = vi.fn(); setup({ disabled: true, onFiles });
    const target = screen.getByRole('button').parentElement as Element;
    drop(target, []); drop(target, [photo()]);
    expect(onFiles).not.toHaveBeenCalled();
  });

  it('locks concurrent submissions and displays supplied per-file progress', async () => {
    let finish: (() => void) | undefined;
    const onFiles = vi.fn((files, report) => {
      report(files[0], { state: 'uploading', progress: 42 });
      return new Promise<void>(resolve => { finish = resolve; });
    });
    setup({ onFiles }); const target = screen.getByRole('button').parentElement as Element;
    drop(target, [photo()]); drop(target, [photo('again.jpg')]);
    expect(onFiles).toHaveBeenCalledTimes(1);
    expect(screen.getByRole('progressbar')).toHaveAttribute('value', '42');
    expect(screen.getByRole('button')).toBeDisabled();
    await act(async () => { finish?.(); });
    expect(screen.getByRole('button')).toBeEnabled();
  });

  it('uses a keyboard-operable browse button and leaves non-file/outside drops untouched', () => {
    setup(); const click = vi.spyOn(input(), 'click');
    screen.getByRole('button').focus(); fireEvent.click(screen.getByRole('button'));
    expect(click).toHaveBeenCalledOnce();
    const textDrop = new Event('drop', { bubbles: true, cancelable: true });
    Object.defineProperty(textDrop, 'dataTransfer', { value: { types: ['text/plain'], files: [] } });
    screen.getByRole('button').parentElement?.dispatchEvent(textDrop);
    expect(textDrop.defaultPrevented).toBe(false);
    const outside = new Event('drop', { bubbles: true, cancelable: true }); document.body.dispatchEvent(outside);
    expect(outside.defaultPrevented).toBe(false);
  });

  it('reports an unexpected overall failure and unlocks for retry', async () => {
    setup({ onFiles: async () => { throw new Error('Reconnect and try again.'); } });
    fireEvent.change(input(), { target: { files: [photo()] } });
    await waitFor(() => expect(screen.getAllByRole('alert')).toHaveLength(2));
    expect(screen.getAllByRole('alert')[0]).toHaveTextContent('Reconnect and try again.');
    expect(screen.getByRole('button')).toBeEnabled();
  });

  it('continues after a partial failure without concurrent uploads or loss of success', async () => {
    const files = [photo('one.jpg'), photo('fail.jpg'), photo('three.jpg')];
    const report = vi.fn(); let inFlight = 0; let maximum = 0;
    const uploaded: string[] = [];
    const count = await runUploadBatch(files, async (file, progress) => {
      inFlight++; maximum = Math.max(maximum, inFlight); progress(50);
      await Promise.resolve(); inFlight--;
      if (file.name === 'fail.jpg') throw new Error('Retry this photo.');
      uploaded.push(file.name);
    }, report, error => (error as Error).message);
    expect(count).toBe(2); expect(maximum).toBe(1);
    expect(uploaded).toEqual(['one.jpg', 'three.jpg']);
    expect(report).toHaveBeenCalledWith(files[1], { state: 'error', message: 'Retry this photo.' });
    expect(report).toHaveBeenCalledWith(files[2], { state: 'uploaded' });
  });

  it('renders mobile tap-to-select without drag-and-drop instructions on coarse pointer / touch devices', () => {
    const originalMatchMedia = window.matchMedia;
    window.matchMedia = vi.fn().mockImplementation((query: string) => ({
      matches: query === '(pointer: coarse)' || query === '(hover: none)',
      media: query,
      onchange: null,
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      addListener: vi.fn(),
      removeListener: vi.fn(),
      dispatchEvent: vi.fn(),
    }));
    try {
      setup({ title: 'Drop a profile photo here', mobileTitle: 'Tap to select profile photo' });
      expect(screen.getByText('Tap to select profile photo')).toBeInTheDocument();
      expect(screen.queryByText('Drop a profile photo here')).not.toBeInTheDocument();
      const click = vi.spyOn(screen.getByLabelText('Drop a profile photo here'), 'click');
      fireEvent.click(screen.getByRole('button', { name: /Browse files for Drop a profile photo here/i }));
      expect(click).toHaveBeenCalledOnce();
    } finally {
      window.matchMedia = originalMatchMedia;
    }
  });

  it('renders mobile UPLOAD button with Upload from Album and Upload from Files menu when mobileMenu is enabled', async () => {
    const originalMatchMedia = window.matchMedia;
    window.matchMedia = vi.fn().mockImplementation((query: string) => ({
      matches: query === '(pointer: coarse)' || query === '(hover: none)',
      media: query,
      onchange: null,
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      addListener: vi.fn(),
      removeListener: vi.fn(),
      dispatchEvent: vi.fn(),
    }));
    try {
      const onFiles = vi.fn();
      setup({ mobileMenu: true, title: 'Drop product photos and videos here', onFiles });
      expect(screen.queryByText('Drop product photos and videos here')).not.toBeInTheDocument();

      const uploadBtn = screen.getByRole('button', { name: /UPLOAD/i });
      expect(uploadBtn).toBeInTheDocument();
      expect(screen.queryByRole('menu')).toBeNull();

      fireEvent.click(uploadBtn);
      const menu = screen.getByRole('menu', { name: 'Choose upload source' });
      expect(menu).toBeInTheDocument();
      expect(screen.getByRole('menuitem', { name: 'Upload from Album' })).toBeInTheDocument();
      expect(screen.getByRole('menuitem', { name: 'Upload from Files' })).toBeInTheDocument();
      expect(screen.getAllByRole('menuitem')).toHaveLength(2);

      const albumInput = screen.getByLabelText('Upload from Album') as HTMLInputElement;
      const filesInput = screen.getByLabelText('Upload from Files') as HTMLInputElement;
      expect(albumInput.accept).toBe('image/*,video/*');
      expect(filesInput.accept).toBe('image/jpeg');

      const albumClick = vi.spyOn(albumInput, 'click');
      fireEvent.click(screen.getByRole('menuitem', { name: 'Upload from Album' }));
      expect(albumClick).toHaveBeenCalledOnce();
      expect(screen.queryByRole('menu')).toBeNull();

      const p = photo('gallery.jpg');
      fireEvent.change(albumInput, { target: { files: [p] } });
      await waitFor(() => expect(onFiles).toHaveBeenCalledWith([p], expect.any(Function)));
    } finally {
      window.matchMedia = originalMatchMedia;
    }
  });
});