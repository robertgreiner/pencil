use std::{
    env,
    ffi::OsString,
    fs,
    io::{self, ErrorKind},
    path::{Path, PathBuf},
    process::{Command, ExitCode},
};

const USAGE: &str = "Usage: pencil [--] [FILE]\n\nOpen a UTF-8 text or Markdown file in Pencil. A missing file is created empty.\nWith no filename, open or activate Pencil.\n\nExamples:\n  pencil draft.md\n  pencil \"notes/First draft.md\"";

enum Action {
    Help,
    Open(Option<PathBuf>),
}

fn parse(args: &[OsString]) -> io::Result<Action> {
    if matches!(args, [arg] if arg == "--help" || arg == "-h") {
        return Ok(Action::Help);
    }
    let args = if matches!(args.first(), Some(arg) if arg == "--") {
        &args[1..]
    } else {
        args
    };
    match args {
        [] => Ok(Action::Open(None)),
        [file] if !file.is_empty() => Ok(Action::Open(Some(PathBuf::from(file)))),
        _ => Err(io::Error::new(ErrorKind::InvalidInput, USAGE)),
    }
}

fn prepare(cwd: &Path, name: &Path) -> io::Result<PathBuf> {
    let path = cwd.join(name);
    let inspect = || match fs::metadata(&path) {
        Ok(m) if m.is_file() => Ok(()),
        Ok(_) => Err(io::Error::new(
            ErrorKind::InvalidInput,
            "not a regular file",
        )),
        Err(e) => Err(e),
    };
    if let Err(e) = inspect() {
        if e.kind() != ErrorKind::NotFound {
            return Err(e);
        }
        // Exclusive creation never truncates an existing file or writes through
        // a dangling symlink. Recheck if another invocation created it first.
        match fs::File::create_new(&path) {
            Ok(_) => (),
            Err(e) if e.kind() == ErrorKind::AlreadyExists => inspect()?,
            Err(e) => return Err(e),
        }
    }
    Ok(path)
}

fn run() -> io::Result<()> {
    let action = parse(&env::args_os().skip(1).collect::<Vec<_>>())?;
    let Action::Open(name) = action else {
        println!("{USAGE}");
        return Ok(());
    };
    // The launcher travels inside the app. Resolve a PATH symlink back to that
    // specific bundle: don't rely on the app's name or the default .md editor.
    let exe = env::current_exe()?.canonicalize()?;
    let app = exe
        .ancestors()
        .nth(3)
        .filter(|p| {
            p.extension().is_some_and(|ext| ext == "app") && p.join("Contents/Info.plist").is_file()
        })
        .ok_or_else(|| {
            io::Error::other("launcher must be run from the built app (a symlink is fine)")
        })?;
    let mut open = Command::new("/usr/bin/open");
    open.arg("-a").arg(app);
    if let Some(name) = name {
        let path = prepare(&env::current_dir()?, &name)
            .map_err(|e| io::Error::new(e.kind(), format!("{}: {e}", name.display())))?;
        open.arg(path);
    }
    if !open.status()?.success() {
        return Err(io::Error::other("macOS could not open the editor"));
    }
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("pencil: {e}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn help_and_literal_help_filename() {
        assert!(matches!(parse(&["-h".into()]).unwrap(), Action::Help));
        assert!(matches!(parse(&["--".into(), "--help".into()]).unwrap(),
                         Action::Open(Some(file)) if file == Path::new("--help")));
        assert!(parse(&["a".into(), "b".into()]).is_err());
        assert!(matches!(parse(&[]).unwrap(), Action::Open(None)));
    }

    #[test]
    fn resolves_from_callers_directory_and_never_clobbers() {
        use std::{os::unix::fs::symlink, time::SystemTime};
        let dir = env::temp_dir().join(format!(
            "pencil-test-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(SystemTime::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir(&dir).unwrap();
        let file = dir.join("draft ①.md");
        assert_eq!(prepare(&dir, Path::new("draft ①.md")).unwrap(), file);
        assert_eq!(fs::metadata(&file).unwrap().len(), 0);
        fs::write(&file, "# Keep this\n").unwrap();
        assert_eq!(prepare(&dir, &file).unwrap(), file);
        assert_eq!(fs::read(&file).unwrap(), b"# Keep this\n");
        symlink("draft ①.md", dir.join("working.md")).unwrap();
        assert!(prepare(&dir, Path::new("working.md")).is_ok());
        symlink("absent.md", dir.join("dangling.md")).unwrap();
        assert!(prepare(&dir, Path::new("dangling.md")).is_err());
        assert!(!dir.join("absent.md").exists());
        assert!(prepare(&dir, Path::new(".")).is_err());
        assert!(prepare(&dir, Path::new("no-folder/draft.md")).is_err());
        fs::remove_dir_all(dir).unwrap();
    }
}
