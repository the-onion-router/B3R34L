- (void)tap {
    if ([BRMediaSource shared].isActive) {
        [[BRMediaSource shared] stop];
        BRPreviewStop();
        [self refresh];
        return;
    }
    // ★ 先にフォルダを空にする（保存後に消すバグの修正）
    NSString *dir = BRMediaFolder();
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

    PHPickerConfiguration *c = [PHPickerConfiguration new];
    c.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
    c.selectionLimit = 10;
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:c];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
